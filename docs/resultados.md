# Resultados de mi ejecución

Datos sacados de los logs que generé en Cloud Shell (`logs/`, no se suben al repo).
Quité el ID del proyecto, las cuentas de servicio, la IP de la instancia y mi correo.

## 1. Base de datos (`logs/database_setup.log`)

```
[1/5] Creating Cloud SQL instance...
      Creating instance (takes 5-10 minutes)...
NAME: restaurant-instance
DATABASE_VERSION: POSTGRES_17
LOCATION: us-central1-f
TIER: db-custom-1-3840
STATUS: RUNNABLE
      ✓ Instance ready
[2/5] Verifying instance state...
      ✓ Instance is RUNNABLE
[3/5] Granting Vertex AI permissions...
      ✓ Permissions granted          # roles/aiplatform.user para la cuenta de servicio de Cloud SQL
[4/5] Creating database...
Created database [restaurant_db].
      ✓ Database 'restaurant_db' ready
[5/5] Seeding database and generating embeddings...
      ✓ Inserted 15 menu items
      ✓ Generated 15 embeddings
Setup complete!
```

## 2. Descarga de MCP Toolbox (`logs/toolbox_dl.log`)

Binario v1.1.0 para Linux: **292 MB** descargados en ~1 minuto (≈4.8 MB/s).

## 3. Servidor MCP Toolbox en local (`logs/mcp_toolbox.log`)

```
INFO "Initialized 1 sources: restaurant-db"
INFO "Initialized 0 authServices: "
INFO "Using Vertex AI backend for Gemini embedding"
INFO "Initialized 1 embeddingModels: gemini-embedding"
INFO "Initialized 4 tools: get-item-details, search-menu-by-description, add-menu-item, search-menu"
INFO "Initialized 1 toolsets: default"
WARN "wildcard (`*`) allows all origin to access the resource and is not secure. ..."
INFO "Server ready to serve!"
```

Actividad registrada:

| Hora (UTC) | Llamada | Qué fue |
|---|---|---|
| 00:45:24 | `GET /api/toolset` → 200 | Listado de herramientas con `curl` |
| 00:45:44 | `POST /api/tool/search-menu/invoke` → 200 (107 ms) | Prueba directa de `search-menu` (platos principales italianos) |
| 00:50:17 – 00:55:19 | 13 × `POST /mcp/` → 200 | El agente ADK conversando con Toolbox por MCP (`ToolboxToolset`) |
| 00:51:51 y 00:55:19 | `Successfully embedded 1 text parameters using model gemini-embedding-001` | Llamadas con embedding automático (`search-menu-by-description` / `add-menu-item`) |

Las advertencias `wildcard (*)` salen porque en local Toolbox acepta cualquier origen y host;
en producción conviene restringirlos con `--allowed-origins` y `--allowed-hosts`.

## 4. Despliegue de Toolbox en Cloud Run (`logs/deploy_toolbox.log`)

```
Building using Dockerfile and deploying container to Cloud Run service [toolbox-service] ... region [us-central1]
Validating configuration........done
Uploading sources...............done
Building Container..............done
Setting IAM Policy..............done
Creating Revision...............done
Routing traffic.....done
Done.
Service [toolbox-service] revision [toolbox-service-00002-rsx] has been deployed and is serving 100 percent of traffic.
Service URL: https://toolbox-service-<número-de-proyecto>.us-central1.run.app
```

La revisión `00002` indica que el servicio se desplegó dos veces (el primer intento se repitió).

## 5. Despliegue del agente y limpieza

El agente `restaurant-agent` también quedó desplegado en Cloud Run (el comando de limpieza lo encontró y lo borró).
Al final eliminé todos los recursos para no generar costos:

```
Deleted service [restaurant-agent].
Deleted service [toolbox-service].
Deleting Cloud SQL instance...      # restaurant-instance
# + repositorio cloud-run-source-deploy de Artifact Registry
```

> Detalle: en una sesión nueva de Cloud Shell hay que volver a cargar las variables
> (`set -a; source .env; set +a` y `gcloud config set project $GOOGLE_CLOUD_PROJECT`);
> si no, `gcloud` falla con *You must specify a region* / *The required property [project] is not currently set*.

## 6. Cambios propios frente al codelab

- `scripts/setup_restaurant_db.py` → lo llamé **`scripts/setup_db.py`** (y ajusté `setup_database.sh`).
- `Dockerfile` del agente:
  - `uv sync --no-dev --no-install-project`: instala solo las dependencias, sin construir el paquete del
    proyecto (que no hace falta en la imagen porque solo se copia `restaurant_agent/`).
  - `uv run --no-sync adk web ...`: arranca sin que `uv` intente volver a sincronizar el entorno al iniciar
    el contenedor.
- Proyecto creado con `uv init` en modo paquete (`src/build_agent_adk_toolbox_cloudsql/`), Python 3.12.
