# Guion del video: Continuous Delivery y Deployment

**Proyecto:** BC3, Suscripción y Calendario de Catering
**Duración objetivo:** 60 a 70 segundos (editado)

## Antes de grabar

- [ ] VM de Azure encendida; revisar la hora del apagado automático.
- [ ] Cambio de la descripción de Swagger preparado y probado, **sin publicar**.
- [ ] Pestañas abiertas: Swagger, `/actuator/info`, GitHub Actions y el repositorio.
- [ ] Abierta la ejecución #10, que se desplegó con aprobación manual.
- [ ] ID de la suscripción de demostración a mano: `SUS-C84F0C34`.
- [ ] Sin tokens, llaves privadas, contraseñas ni archivos `.env` en pantalla.

## Guion

| Tiempo | En pantalla | Narración |
| :--- | :--- | :--- |
| 0:00 - 0:08 | Repositorio en GitHub. | "Este es el microservicio de suscripciones de catering, desarrollado con Java 21 y Spring Boot, y desplegado en una máquina virtual de Azure con Docker Compose." |
| 0:08 - 0:15 | Swagger sin la descripción y `/actuator/info` con el SHA actual. | "Antes del cambio, Swagger no muestra una descripción, y este endpoint indica la versión desplegada." |
| 0:15 - 0:21 | Terminal: commit y `git push origin main`. | "Publico un cambio en la rama principal, y ese push inicia el pipeline." |
| 0:21 - 0:31 | Grafo de Actions: formato, build, tests y contratos en verde. | "La integración continua verifica el formato, compila, ejecuta las pruebas y los contratos con Pact, y envía el análisis a SonarCloud." |
| 0:31 - 0:39 | Job `Publish image` en verde. | "Si el pipeline continúa, se construye una imagen Docker y se publica en Docker Hub, etiquetada con el SHA del commit." |
| 0:39 - 0:49 | Log de `Deploy to production`: `deployment succeeded` y `Smoke test` en UP. | "Luego, GitHub Actions se conecta por SSH y ejecuta un script que descarga la imagen, actualiza la aplicación y comprueba su salud." |
| 0:49 - 0:58 | Swagger con la descripción nueva, `/actuator/info` con el SHA nuevo y el GET de la suscripción con 200. | "El cambio ya está visible, la versión coincide con el commit y la suscripción creada anteriormente se conserva." |
| 0:58 - 1:08 | Ejecución #10: despliegue aprobado manualmente. | "Primero implementé Continuous Delivery, con aprobación manual, como en esta ejecución. Después activé Continuous Deployment para desplegar automáticamente." |

## Consejos de grabación

1. Grabar la escena "antes" **antes** de hacer `push`: el despliegue es automático.
2. Pausar o cortar las esperas. La última ejecución tardó unos 6 minutos.
3. Mostrar el mismo SHA en tres lugares: el commit, la ejecución y `/actuator/info`.
4. Ampliar el zoom del navegador y la fuente de la terminal.
5. Ensayar la narración una vez y medir el tiempo.

## Revisión antes de entregar

- [ ] El video no supera los 2 minutos.
- [ ] El texto y los SHA se leen con claridad.
- [ ] No aparece información secreta.
- [ ] El enlace del video se abre desde una ventana privada.
- [ ] Se incluye el enlace del repositorio: <https://github.com/McAlvaro/ms-catering-subscription>
- [ ] Después de verificar la entrega, desasignar la VM desde el portal de Azure.

## Si preguntan por el rollback

Si la nueva versión no queda sana, el script intenta restaurar la imagen anterior. Este comportamiento se probó en un entorno local, no en Azure. No revierte las migraciones de la base de datos ni los cambios de Docker Compose.
