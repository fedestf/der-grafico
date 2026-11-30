-- =====================================================================
-- Auditoría del Data Hub: tabla única audit_log
-- Base: Lakebase (Postgres 17) · esquema app_data_hub
--
-- REFERENCIA. La tabla la crea la migración Alembic
-- alembic/versions/0001_initial_schema.py (repo databricks-apps-data-hub).
-- No ejecutes este DDL en lugar de la migración.
-- =====================================================================

CREATE TABLE IF NOT EXISTS app_data_hub.audit_log (
  audit_log_id         BIGINT      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name           TEXT        NOT NULL,                -- tabla que cambió
  record_id            TEXT        NOT NULL,                -- '<id>' o '<a>:<b>' si la PK es compuesta
  action               TEXT        NOT NULL,                -- INSERT / UPDATE / DELETE
  changed_by_entra_id  TEXT,                                -- actor (snapshot)
  changed_by_email     TEXT,                                -- actor legible (snapshot)
  changed_at           TIMESTAMPTZ NOT NULL DEFAULT now(),  -- cuándo ocurrió
  old_values           JSONB,                               -- estado anterior (NULL en INSERT)
  new_values           JSONB,                               -- estado nuevo    (NULL en DELETE)
  CONSTRAINT ck_audit_log_action CHECK (action IN ('INSERT','UPDATE','DELETE'))
);

-- Append-only por convención: la app solo hace INSERT. La base no lo fuerza.
-- table_name no tiene CHECK: hoy la app audita domain, subdomain, collection,
-- collection_owner, collection_table, source_system, usage_context,
-- usage_condition, data_table y data_field.

-- =====================================================================
-- EJEMPLOS DE ESCRITURA (lo que hace AuditLogRepository.add, en la misma
-- transacción que la operación de negocio)
-- =====================================================================

-- 1) PK simple: UPDATE de una colección (solo los campos que cambiaron)
INSERT INTO app_data_hub.audit_log
  (table_name, record_id, action, changed_by_entra_id, changed_by_email, old_values, new_values)
VALUES (
  'collection', '4217', 'UPDATE',
  '00000000-0000-0000-0000-000000000099', 'admin@empresa.com',
  '{"is_published": false}'::jsonb,
  '{"is_published": true}'::jsonb
);

-- 2) PK compuesta: alta de un owner de colección
INSERT INTO app_data_hub.audit_log
  (table_name, record_id, action, changed_by_entra_id, changed_by_email, old_values, new_values)
VALUES (
  'collection_owner', '4217:a1b2c3d4-0000-0000-0000-000000000001', 'INSERT',
  '00000000-0000-0000-0000-000000000099', 'admin@empresa.com',
  NULL,
  '{"collection_id": 4217, "owner_entra_id": "a1b2c3d4-0000-0000-0000-000000000001", "owner_email": "juan.perez@empresa.com"}'::jsonb
);

-- 3) PK compuesta: baja de un vínculo colección-tabla
INSERT INTO app_data_hub.audit_log
  (table_name, record_id, action, changed_by_entra_id, changed_by_email, old_values, new_values)
VALUES (
  'collection_table', '4217:88', 'DELETE',
  '00000000-0000-0000-0000-000000000099', 'admin@empresa.com',
  '{"collection_id": 4217, "data_table_id": 88, "table_name": "catalogo.esquema.tabla"}'::jsonb,
  NULL
);

-- =====================================================================
-- EJEMPLOS DE CONSULTA
-- =====================================================================

-- Historial completo de una colección (PK simple)
SELECT audit_log_id, action, changed_at, changed_by_email, old_values, new_values
FROM app_data_hub.audit_log
WHERE table_name = 'collection'
  AND record_id = '4217'
ORDER BY changed_at;

-- Altas y bajas de owners de una colección (PK compuesta)
SELECT split_part(record_id, ':', 2) AS owner_entra_id, action, changed_at, changed_by_email
FROM app_data_hub.audit_log
WHERE table_name = 'collection_owner'
  AND record_id LIKE '4217:%'
ORDER BY changed_at;

-- Cuándo se publicó o despublicó una colección (campo dentro del JSONB)
SELECT changed_at, changed_by_email,
       old_values ->> 'is_published' AS antes,
       new_values ->> 'is_published' AS despues
FROM app_data_hub.audit_log
WHERE table_name = 'collection'
  AND record_id = '4217'
  AND new_values ? 'is_published'
ORDER BY changed_at;

-- Quién hizo cambios en las últimas 24 h, sobre cualquier tabla
SELECT table_name, action, record_id, changed_by_email, changed_at
FROM app_data_hub.audit_log
WHERE changed_at >= now() - interval '24 hours'
ORDER BY changed_at DESC;
