# Auditoría del Data Hub: tabla única `audit_log`

Una sola tabla genérica, `app_data_hub.audit_log` en Lakebase (Postgres 17), registra los
cambios que hace la app. La definición vigente está en
`alembic/versions/0001_initial_schema.py` del repo `databricks-apps-data-hub`;
[`audit_log.sql`](audit_log.sql) tiene el DDL equivalente y ejemplos de consulta.

## Esquema

| Columna | Tipo | Nulo | Descripción |
|---|---|---|---|
| `audit_log_id` | `BIGINT GENERATED ALWAYS AS IDENTITY` | no | PK de la entrada. |
| `table_name` | `TEXT` | no | Tabla que cambió. |
| `record_id` | `TEXT` | no | PK de la fila afectada como texto (ver abajo). |
| `action` | `TEXT` | no | `INSERT`, `UPDATE` o `DELETE` (CHECK `ck_audit_log_action`). |
| `changed_by_entra_id` | `TEXT` | sí | Actor: Object ID de Entra (snapshot). |
| `changed_by_email` | `TEXT` | sí | Actor: correo (snapshot). |
| `changed_at` | `TIMESTAMPTZ` | no | Cuándo ocurrió. Default `now()`. |
| `old_values` | `JSONB` | sí | Estado anterior. NULL en `INSERT`. |
| `new_values` | `JSONB` | sí | Estado nuevo. NULL en `DELETE`. |

## Qué se audita

Según los `audit.add(...)` del código de la app (`data_hub/data-hub-app/src/`):

| Tabla | Operaciones auditadas |
|---|---|
| `collection` | alta, edición, publicar, despublicar, activar, desactivar y borrado |
| `collection_owner` | alta y baja de owners (también al crear o borrar una colección y al borrar un owner del catálogo `owner`) |
| `collection_table` | alta y baja de vínculos (también al crear o borrar una colección o una tabla y en el escaneo) |
| `domain`, `subdomain` | alta, edición y borrado |
| `source_system`, `usage_context`, `usage_condition` | alta, edición y borrado |
| `data_table`, `data_field` | escaneo de tabla (INSERT/UPDATE/DELETE) y borrado de tabla |

No se auditan: `access_request` (las solicitudes guardan su propio historial en las
columnas de aprobador y cumplimentador), `access_request_status`, `owner` (alta y baja del
catálogo; sí se audita el efecto sobre `collection_owner`), `app_user` (la carga un Job) ni
`app_group` / `app_group_permission`.

## Decisiones de diseño

### 1. `record_id` como texto

- PK simple: el id tal cual, por ejemplo `'4217'`.
- PK compuesta: los valores unidos con `:` en el orden de la PK:
  `collection_owner` → `'<collection_id>:<owner_entra_id>'`,
  `collection_table` → `'<collection_id>:<data_table_id>'`.

El historial de una fila se busca por `(table_name, record_id)`; para todas las filas de
una colección en una tabla puente alcanza con `record_id LIKE '4217:%'`.

### 2. `(table_name, record_id)` no es `UNIQUE`

Es la clave lógica del historial, pero una fila editada N veces produce N entradas. La
unicidad la da `audit_log_id`.

### 3. Sin FK real

`record_id` apunta a filas de tablas distintas, así que no puede tener FK. En el DER se
dibuja como relación lógica (línea punteada).

### 4. Append-only por convención de la app

La app solo inserta en `audit_log`: no hay código que haga `UPDATE` ni `DELETE` sobre la
tabla. La base no lo impide con un trigger ni con permisos; `0002_grants.py` solo da
`SELECT` a los roles de grupo admin.

### 5. Valores en `JSONB`

- `INSERT`: `new_values` con los campos de la fila nueva.
- `UPDATE`: `old_values` y `new_values` con **solo los campos que cambiaron**. Si no cambia
  nada, no se escribe la fila de auditoría.
- `DELETE`: `old_values` con el último estado completo.

## Cómo se puebla

La capa de rutas llama a `AuditLogRepository.add(...)` dentro de la misma transacción que
la operación de negocio, así que el cambio y su auditoría se confirman o se descartan
juntos. El actor sale de la identidad del usuario (`current_user.me()`).
