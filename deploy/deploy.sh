#!/usr/bin/env bash
# Rolls out one application image on the single-host demo deployment, with automatic rollback.
#
# Usage (from DEPLOY_PATH, which holds docker-compose.prod.yml and .env):
#   ./deploy.sh <40-character lowercase commit SHA>
#
# Exit codes:
#   0   the new image is running and healthy
#   1   the deployment failed and the previous image is healthy again, or it failed
#       before the application was touched (for example, the image pull failed)
#   2   wrong usage or unmet precondition; nothing was touched
#   3   the deployment failed and the rollback failed too; manual intervention is required
#   75  another deployment holds the lock
#
# Only the application image is rolled back. Liquibase migrations and compose file
# changes are NOT reverted.

set -Eeuo pipefail
umask 077
export LC_ALL=C

readonly IMAGE_REPOSITORY=alv641/ms-catering-subscription
readonly COMPOSE_FILE=docker-compose.prod.yml
readonly ENV_FILE=.env
readonly HISTORY_FILE=deploy-history.log
readonly LOCK_FILE=.deploy.lock
readonly WAIT_TIMEOUT_SECONDS=300
readonly HEALTH_ATTEMPTS=12
readonly HEALTH_RETRY_SECONDS=5

NEW_IMAGE=""
PREVIOUS_IMAGE=""
APP_PORT=""
# Set while the running application may differ from the image recorded in .env.
rollout_pending=0
env_tmp=""

# A lost output channel (for example, a dropped SSH session) must not abort the script:
# if writing fails, further output is discarded so that a rollback can still complete.
log() {
    printf '[deploy] %s\n' "$*" >&2 || exec >/dev/null 2>&1
}

die() {
    local code=$1
    shift
    log "$*"
    exit "$code"
}

compose_with() {
    local image=$1
    shift
    APP_IMAGE="$image" docker compose -f "$COMPOSE_FILE" "$@"
}

# Reads one value from .env without sourcing it, so its content is never executed.
read_env_value() {
    local key=$1 value
    value=$(sed -n "s/^${key}=//p" "$ENV_FILE" | tail -n 1)
    value=${value%$'\r'}
    value=${value%%[[:space:]]#*}
    value=${value%"${value##*[![:space:]]}"}
    if [[ $value == \"*\" || $value == \'*\' ]]; then
        value=${value:1:${#value}-2}
    fi
    printf '%s' "$value"
}

ensure_image() {
    docker image inspect "$1" >/dev/null 2>&1 || docker pull "$1"
}

verify_health() {
    local attempt body
    for ((attempt = 1; attempt <= HEALTH_ATTEMPTS; attempt++)); do
        if body=$(curl -fsS --max-time 5 "http://127.0.0.1:${APP_PORT}/actuator/health" 2>/dev/null) &&
            [[ $body == *'"status":"UP"'* ]]; then
            return 0
        fi
        ((attempt == HEALTH_ATTEMPTS)) || sleep "$HEALTH_RETRY_SECONDS"
    done
    log "health endpoint did not report UP"
    return 1
}

verify_running_image() {
    local image=$1 container running
    container=$(compose_with "$image" ps -q app) || return 1
    [[ -n $container ]] || return 1
    running=$(docker inspect --format '{{.Config.Image}}' "$container") || return 1
    if [[ $running != "$image" ]]; then
        log "container runs ${running}, expected ${image}"
        return 1
    fi
}

# Callers test the result, which disables "set -e" in here: every step is chained explicitly.
start_app() {
    local image=$1
    compose_with "$image" up -d --pull never --wait --wait-timeout "$WAIT_TIMEOUT_SECONDS" app &&
        verify_health &&
        verify_running_image "$image"
}

roll_back() {
    log "deployment of ${NEW_IMAGE} failed; last application log lines:"
    compose_with "$NEW_IMAGE" logs --no-color --tail=100 app || log "could not read the application logs"

    if [[ -z $PREVIOUS_IMAGE ]]; then
        log "no previous image is recorded in ${ENV_FILE}; stopping the failed application"
        compose_with "$NEW_IMAGE" stop app || log "could not stop the application"
        return 1
    fi

    log "rolling back to ${PREVIOUS_IMAGE}"
    ensure_image "$PREVIOUS_IMAGE" && start_app "$PREVIOUS_IMAGE"
}

# Runs on every exit. It rolls back whenever a rollout started and was not committed,
# which covers failed checks, unexpected errors under "set -e" and trapped signals.
on_exit() {
    local status=$?
    trap - EXIT
    trap '' HUP INT TERM PIPE
    set +e
    [[ -z $env_tmp ]] || rm -f -- "$env_tmp"
    if ((rollout_pending)); then
        if roll_back; then
            log "rollback succeeded; ${ENV_FILE} was not changed"
            status=1
        else
            log "ROLLBACK FAILED; ${ENV_FILE} was not changed; manual intervention is required"
            status=3
        fi
    fi
    exit "$status"
}

on_signal() {
    local name=$1 code=$2
    trap '' HUP INT TERM PIPE
    # The terminal or SSH channel is gone, so writing to it would break the rollback.
    if [[ $name == HUP || $name == PIPE ]]; then
        exec >/dev/null 2>&1
    fi
    log "received SIG${name}"
    exit "$code"
}

record_deployment() {
    env_tmp=$(mktemp "./${ENV_FILE}.XXXXXX")
    APP_IMAGE_LINE="APP_IMAGE=${NEW_IMAGE}" awk '
        /^APP_IMAGE=/ { if (!written) print ENVIRON["APP_IMAGE_LINE"]; written = 1; next }
        { print }
        END { if (!written) print ENVIRON["APP_IMAGE_LINE"] }
    ' "$ENV_FILE" >"$env_tmp"
    chmod 600 "$env_tmp"
    # From the rename onwards, .env and the running application agree: do not interrupt.
    trap '' HUP INT TERM PIPE
    mv -f -- "$env_tmp" "$ENV_FILE"
    rollout_pending=0
    env_tmp=""
    printf '%s deployed=%s previous=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$NEW_IMAGE" "${PREVIOUS_IMAGE:-none}" \
        >>"$HISTORY_FILE" || log "warning: could not append to ${HISTORY_FILE}"
}

# Best effort: keeps only the new and previous images of this repository.
# It never removes volumes.
clean_up_images() {
    local images image
    images=$(docker image ls --format '{{.Repository}}:{{.Tag}}' "$IMAGE_REPOSITORY") || return 0
    while IFS= read -r image; do
        case $image in
            "" | *:"<none>" | "$NEW_IMAGE" | "$PREVIOUS_IMAGE") continue ;;
        esac
        docker image rm "$image" >/dev/null 2>&1 || log "warning: could not remove ${image}"
    done <<<"$images"
    docker image prune -f >/dev/null 2>&1 || log "warning: could not prune dangling images"
}

main() {
    if (($# != 1)) || [[ ! $1 =~ ^[0-9a-f]{40}$ ]]; then
        die 2 "usage: deploy.sh <40-character lowercase commit SHA>"
    fi
    NEW_IMAGE="${IMAGE_REPOSITORY}:$1"

    cd -- "$(dirname -- "${BASH_SOURCE[0]}")" || die 2 "cannot enter the script directory"

    exec 9>"$LOCK_FILE" || die 2 "cannot open ${LOCK_FILE}"
    flock -n 9 || die 75 "another deployment is in progress"

    command -v curl >/dev/null || die 2 "curl is not installed"
    [[ -f $ENV_FILE ]] || die 2 "${ENV_FILE} not found in $(pwd)"
    compose_with "$NEW_IMAGE" config -q || die 2 "invalid compose configuration"

    PREVIOUS_IMAGE=$(read_env_value APP_IMAGE)
    APP_PORT=$(read_env_value APP_HOST_PORT)
    APP_PORT=${APP_PORT:-8080}
    [[ $APP_PORT =~ ^[0-9]+$ ]] || die 2 "APP_HOST_PORT in ${ENV_FILE} must be a port number"

    trap on_exit EXIT
    trap 'on_signal HUP 129' HUP
    trap 'on_signal INT 130' INT
    trap 'on_signal TERM 143' TERM
    trap 'on_signal PIPE 141' PIPE

    log "deploying ${NEW_IMAGE} (previous: ${PREVIOUS_IMAGE:-none})"
    ensure_image "$NEW_IMAGE" || die 1 "cannot pull ${NEW_IMAGE}; nothing was changed"
    compose_with "$NEW_IMAGE" up -d --wait --wait-timeout "$WAIT_TIMEOUT_SECONDS" db ||
        die 1 "the database is not healthy; the application was not changed"

    rollout_pending=1
    # On failure, on_exit performs the rollback and sets the final exit code.
    start_app "$NEW_IMAGE" || exit 1

    record_deployment
    log "deployment succeeded: ${NEW_IMAGE}"
    clean_up_images || log "warning: image clean-up failed"
}

main "$@"
