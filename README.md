# DER del Data Hub (Lakebase, esquema `app_data_hub`)

Diagrama entidad-relación de la base del Data Hub en **Lakebase (Postgres 17)**, esquema
`app_data_hub`. Son **17 tablas**. La fuente de verdad del esquema es la migración
`data_hub/data-hub-app/alembic/versions/0001_initial_schema.py` del repo
`databricks-apps-data-hub`; si el DER y la migración difieren, vale la migración.

![DER](der_catalogo_web.png)

## Archivos

| Archivo | Descripción |
|---|---|
| [`der.dot`](der.dot) | **Fuente** Graphviz (editable). Las imágenes salen de acá. |
| [`der_catalogo.mmd`](der_catalogo.mmd) | Mismo modelo en Mermaid (`erDiagram`). Índices y CHECK van como comentarios al pie. |
| [`der_catalogo.svg`](der_catalogo.svg) | Versión vectorial. |
| [`der_catalogo.png`](der_catalogo.png) | Alta resolución (8760×5280, ~1,6 MB). |
| [`der_catalogo_web.png`](der_catalogo_web.png) | Resolución intermedia (4380×2640, ~530 KB). Es la que muestra este README. |
| [`der_catalogo_small.png`](der_catalogo_small.png) | Vista previa liviana (1200×723, ~130 KB). |
| [`audit_design.md`](audit_design.md) | Diseño de la auditoría (`audit_log`): qué se audita y cómo. |
| [`audit_log.sql`](audit_log.sql) | DDL de referencia de `audit_log` y ejemplos de escritura y consulta. |

## Tablas por grupo

El color del encabezado de cada tabla indica su grupo:

| Grupo | Tablas |
|---|---|
| Jerarquía (verde) | `domain`, `subdomain`, `collection` |
| Catálogos (violeta) | `usage_context`, `usage_condition` |
| Activos de datos (marrón) | `source_system`, `data_table`, `data_field` |
| Puente N:M (naranja) | `collection_table` |
| Owners (azul) | `owner`, `collection_owner` |
| Solicitudes de acceso (violeta, fondo lila) | `access_request_status`, `access_request` |
| Usuarios y autorización (verde azulado) | `app_user`, `app_group`, `app_group_permission` |
| Auditoría (gris) | `audit_log` |

## Convenciones del modelo

- **Tipos Postgres**: `BIGINT GENERATED ALWAYS AS IDENTITY` en las PK numéricas, `TEXT`,
  `BOOLEAN`, `INTEGER`, `TIMESTAMPTZ` y `JSONB`.
- **Timestamps**: `created_at` y `updated_at` (`TIMESTAMPTZ NOT NULL DEFAULT now()`) en
  todas las tablas, salvo `audit_log` (usa `changed_at`), `app_group_permission` (solo
  `created_at`) y `app_user` (sin timestamps; la carga un Job).
- **Snapshots del actor**: las personas se guardan como `<rol>_entra_id` + `<rol>_email`
  (`requester_*`, `approver_*`, `fulfiller_*`, `changed_by_*`, `owner_*`), sin FK. En el
  diagrama se dibujan como relación lógica (línea punteada) hacia `app_user` y `owner`.
- **`updated_by`** guarda el correo de quien hizo el último cambio en `domain`,
  `subdomain`, `collection`, `data_table`, `data_field` y `collection_table`.
- **ON DELETE**: `RESTRICT` en `subdomain → domain`, `collection → subdomain` y
  `collection_table → collection`; `CASCADE` en `app_group_permission → app_group`. El
  resto de las FK no declara `ON DELETE` (queda en `NO ACTION`).
- **Índices** (además de PK y UNIQUE): `ix_access_request_requester_created`
  (`lower(requester_email), created_at`), `ix_access_request_collection_status`,
  `ix_access_request_status_created`, `ix_collection_owner_entra_id`,
  `ix_collection_owner_email` (`lower(owner_email)`), `ix_collection_table_data_table`,
  `ix_collection_subdomain` e `ix_data_table_source_system`. En el diagrama aparecen como
  filas `IX` al pie de cada tabla.
- **`audit_log` es append-only** por convención de la app (solo hace `INSERT`).
  `record_id` es texto (`'<id>'` o `'<a>:<b>'` para PK compuestas) y apunta a cualquier
  tabla auditada, sin FK. Detalle en [`audit_design.md`](audit_design.md).
- **Usuarios**: `app_user` es el directorio de Entra ID; la sincroniza un Job y la app
  solo la lee.
- **Owners**: `owner` es el catálogo de owners habilitados; `collection_owner` asigna
  owners a cada colección por `owner_entra_id` (snapshot, sin FK a `owner`).
- **Autorización por grupos guardada en la base**: la app toma los grupos del token del
  usuario (`current_user.me()`) y los busca en `app_group` (`group_key` = nombre del grupo
  en minúsculas). Cada grupo tiene sus permisos en `app_group_permission`. La migración
  carga `TLAC-DATAMARKET-ADMIN` (bootstrap admin, todos los permisos),
  `TLAC-ALLUSERS-DATABRICKS` y `TLAC-ALLUSERS-TDB DATABRICKS` (`domains:read`,
  `collection:read`). Al arrancar, la app asegura `admins` y `TLAC-DATAMARKET-ADMIN` como
  bootstrap admin con `authz:manage`.
- **Estados de solicitud** (`access_request_status`, seed de la migración):
  `PENDING_OWNER_APPROVAL` (etapa `OWNER`), `PENDING_FULFILLMENT` (etapa `FULFILLER`),
  `REJECTED_BY_OWNER`, `REJECTED_BY_FULFILLER`, `CANCELLED_BY_USER` y `FULFILLED`
  (cerrados, sin etapa). Dos CHECK exigen que un estado abierto tenga etapa y uno cerrado
  no.

## Regenerar el diagrama

`der.dot` es la fuente. Con Graphviz nativo:

```bash
dot -Tsvg der.dot -o der_catalogo.svg
dot -Tpng -Gdpi=192 der.dot -o der_catalogo.png
```

Sin Graphviz nativo, con Node y Graphviz WASM:

```bash
npm install @hpcc-js/wasm-graphviz sharp
node -e "import('@hpcc-js/wasm-graphviz').then(async ({Graphviz})=>{const g=await Graphviz.load();require('fs').writeFileSync('der_catalogo.svg',g.dot(require('fs').readFileSync('der.dot','utf8')));})"
```

La versión actual se generó sin Graphviz ni Node: Microsoft Edge en modo headless cargó
Graphviz WASM (`@viz-js/viz` desde jsDelivr) para pasar `der.dot` a SVG (`--dump-dom`) y
después sacó los PNG con `--screenshot` a escala 2×, 1× y 1200 px de ancho.

> Si rasterizás el SVG con `sharp` o librsvg, revisá que la fuente tenga los glifos `·` y
> las tildes; el navegador sí los tiene.
