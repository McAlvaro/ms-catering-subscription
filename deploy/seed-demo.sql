-- =============================================================================
-- DEMO ONLY - FICTITIOUS DATA
--
-- Shortcut that BYPASSES the real event integration. In the real system these
-- local read models are fed only by inbound events from BC1 (patients and
-- addresses) and BC2 (diet plans). This script writes them directly so that the
-- API can be demonstrated without Kafka. It records no inbound-event receipts.
-- Never run it against a database that holds real data.
--
-- Run from the directory that holds docker-compose.prod.yml and .env (deploy/ in
-- the repository), once the application is healthy (Liquibase creates the tables
-- when the application starts). On a server, copy this file there first:
--
--   docker compose -f docker-compose.prod.yml exec -T db sh -c 'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' < seed-demo.sql
--
-- Safe to run more than once: existing rows are left untouched.
--
-- Seeded data:
--   patients   PAC-DEMO0001 (address DIR-DEMO0001)
--              PAC-DEMO0002 (address DIR-DEMO0002)
--   diet plan  PLAN-DEMO0001, BASE, 30 days from 2026-12-14 to 2027-01-12,
--              breakfast, lunch and dinner every day
--
-- Example request: POST /api/subscriptions (Content-Type: application/json)
--
--   {
--     "patientId": "PAC-DEMO0001",
--     "dietPlanId": "PLAN-DEMO0001",
--     "startDate": "2026-12-14",
--     "endDate": "2027-01-12",
--     "serviceType": "FULL",
--     "totalPrice": 450.00,
--     "acceptedConditions": "Demo terms and conditions accepted",
--     "deliveryAddressId": "DIR-DEMO0001",
--     "prefTimeStart": "07:00",
--     "prefTimeEnd": "09:00",
--     "prefSpecialInstructions": "Leave at the front desk"
--   }
--
-- Date rules:
--   * startDate and endDate must match the diet-plan period exactly.
--   * A pause must start at least 48 hours ahead and stay within the period.
--   * These fixed dates are meant for demos run during December 2026. To move
--     them, change @plan_start before the first load and use matching dates in
--     the requests. Keep the start date in the year in which the subscriptions
--     are created, because contract code numbering relies on it.
--   * Each patient can hold only one ACTIVE or PAUSED subscription.
-- =============================================================================

SET @plan_start = DATE '2026-12-14';

START TRANSACTION;

-- BC1 projection: patients.
INSERT INTO patient_references (patient_id, patient_name, active, updated_at)
VALUES
    ('PAC-DEMO0001', 'Demo Patient One', TRUE, UTC_TIMESTAMP()),
    ('PAC-DEMO0002', 'Demo Patient Two', TRUE, UTC_TIMESTAMP())
ON DUPLICATE KEY UPDATE patient_id = patient_references.patient_id;

-- BC1 projection: delivery addresses (alias and reference are required to close a consolidated calendar).
INSERT INTO patient_address_references
    (address_id, patient_id, alias, street, reference, city, latitude, longitude)
VALUES
    ('DIR-DEMO0001', 'PAC-DEMO0001', 'Home', '123 Example Street', 'Blue door', 'Demo City', -17.7833000, -63.1821000),
    ('DIR-DEMO0002', 'PAC-DEMO0002', 'Office', '456 Sample Avenue', 'Second floor', 'Demo City', -17.7900000, -63.1750000)
ON DUPLICATE KEY UPDATE address_id = patient_address_references.address_id;

-- BC2 projection: diet plan header. A BASE plan has no owner patient.
INSERT INTO diet_plan_projections (id, plan_type, owner_patient_id, active, effective_start, duration_days)
VALUES ('PLAN-DEMO0001', 'BASE', NULL, TRUE, @plan_start, 30)
ON DUPLICATE KEY UPDATE id = diet_plan_projections.id;

-- BC2 projection: the application requires exactly one day per number from 1 to duration_days.
INSERT INTO diet_plan_days (id, plan_id, day_number, meal_count)
WITH RECURSIVE numbers (n) AS (
    SELECT 1
    UNION ALL
    SELECT n + 1 FROM numbers WHERE n < 30
)
SELECT CONCAT('DPD-DEMO-', LPAD(n, 2, '0')), 'PLAN-DEMO0001', n, 3
FROM numbers
ON DUPLICATE KEY UPDATE id = diet_plan_days.id;

-- BC2 projection: three meals per day, matching meal_count above.
INSERT INTO diet_plan_meals (id, day_id, meal_time, meal_type)
SELECT CONCAT(d.id, '-', m.code), d.id, m.meal_time, m.meal_type
FROM diet_plan_days d
CROSS JOIN (
    SELECT 'B' AS code, '08:00' AS meal_time, 'BREAKFAST' AS meal_type
    UNION ALL SELECT 'L', '13:00', 'LUNCH'
    UNION ALL SELECT 'D', '19:00', 'DINNER'
) AS m
WHERE d.plan_id = 'PLAN-DEMO0001'
ON DUPLICATE KEY UPDATE id = diet_plan_meals.id;

-- BC2 projection: one recipe per meal.
INSERT INTO diet_plan_recipes (id, meal_id, recipe_id, recipe_name, portion_grams)
SELECT CONCAT(m.id, '-R'), m.id, r.recipe_id, r.recipe_name, r.portion_grams
FROM diet_plan_meals m
JOIN diet_plan_days d ON d.id = m.day_id
JOIN (
    SELECT 'BREAKFAST' AS meal_type, 'REC-DEMO0001' AS recipe_id, 'Oatmeal with fruit' AS recipe_name,
           250 AS portion_grams
    UNION ALL SELECT 'LUNCH', 'REC-DEMO0002', 'Grilled chicken with vegetables', 400
    UNION ALL SELECT 'DINNER', 'REC-DEMO0003', 'Vegetable soup', 350
) AS r ON r.meal_type = m.meal_type
WHERE d.plan_id = 'PLAN-DEMO0001'
ON DUPLICATE KEY UPDATE id = diet_plan_recipes.id;

COMMIT;
