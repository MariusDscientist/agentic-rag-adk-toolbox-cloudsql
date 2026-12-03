# Bitácora: lo que hice paso a paso

Codelab: *Base de datos como herramienta: RAG agente con ADK, MCP Toolbox y Cloud SQL*.
Fecha: 2 de diciembre de 2026. Entorno: Google Cloud Shell (editor + terminal).

> Las salidas que aparecen aquí son las que el codelab indica para cada paso.
> Las capturas de mi propia ejecución van en [`docs/capturas/`](capturas/).

---

## Paso 1 — Introducción

Objetivo: construir un agente que use una base de datos **como herramienta**, sin escribir código de conexión,
consultas ni embeddings dentro del agente. Todo eso se declara en YAML y lo resuelve **MCP Toolbox for Databases**.

## Paso 2 — Configurar el entorno

1. Abrí Cloud Shell y creé el directorio de trabajo:
   ```bash
   mkdir -p ~/build-agent-adk-toolbox-cloudsql
   cloudshell workspace ~/build-agent-adk-toolbox-cloudsql && cd ~/build-agent-adk-toolbox-cloudsql
   mkdir -p scripts logs
   ```
2. Creé el `.env` con la ubicación:
   ```bash
   echo "GOOGLE_CLOUD_LOCATION=global" > .env   # Vertex AI / Gemini
   echo "REGION=us-central1" >> .env            # Cloud SQL, Cloud Run, Artifact Registry
   ```
3. Configuré el proyecto con el script del codelab (`setup_verify_trial_project.sh`), que valida la cuenta de
   facturación de prueba, crea/reutiliza el proyecto, lo guarda en `.env` y lo deja activo en `gcloud`.
4. Habilité las APIs: Vertex AI, Cloud SQL Admin, Compute Engine, Cloud Run, Cloud Build y Artifact Registry.

## Paso 3 — Scripts de inicialización de la base de datos

1. Agregué al `.env` las variables de la base (`DB_PASSWORD`, `DB_INSTANCE=restaurant-instance`, `DB_NAME=restaurant_db`).
2. Escribí [`scripts/setup_database.sh`](../scripts/setup_database.sh), que en 5 pasos:
   1. Crea la instancia **Cloud SQL PostgreSQL 17**, tier `db-custom-1-3840` (1 vCPU dedicada, 3.75 GB),
      con `--enable-google-ml-integration` (los tiers compartidos no soportan la integración con Vertex AI).
   2. Verifica que la instancia esté en estado `RUNNABLE`.
   3. Da el rol `roles/aiplatform.user` a la cuenta de servicio de la instancia, para que SQL pueda llamar a Vertex AI.
   4. Crea la base `restaurant_db`.
   5. Ejecuta el script de carga de datos.
3. Escribí [`scripts/setup_restaurant_db.py`](../scripts/setup_restaurant_db.py), que:
   - Se conecta con `cloud-sql-python-connector` (pg8000) usando las credenciales por defecto (ADC).
   - Instala las extensiones `google_ml_integration` (función `embedding()` en SQL) y `vector` (pgvector).
   - Crea la tabla `menu_items` con la columna `description_embedding vector(3072)`.
   - Inserta **15 platos** (italianos, japoneses, tailandeses, franceses, indios, etc.).
   - Espera 60 s a que se propague el permiso IAM y genera los embeddings **dentro de la base**:
     ```sql
     UPDATE menu_items
     SET description_embedding = embedding('gemini-embedding-001', description)::vector
     WHERE description_embedding IS NULL;
     ```

## Paso 4 — Crear e inicializar la base de datos

```bash
uv init
uv add cloud-sql-python-connector --extra pg8000
uv add python-dotenv
bash scripts/setup_database.sh > logs/database_setup.log 2>&1 &
curl -O https://storage.googleapis.com/mcp-toolbox-for-databases/v1.1.0/linux/amd64/toolbox > logs/toolbox_dl.log 2>&1 &
```
La creación de la instancia y la descarga del binario de Toolbox corrieron en segundo plano mientras avanzaba.

## Paso 5 — Configurar MCP Toolbox (`tools.yaml`)

Escribí [`tools.yaml`](../tools.yaml) como YAML de varios documentos (separados por `---`):

1. **Fuente** `restaurant-db` (`cloud-sql-postgres`), con variables `${...}` que se resuelven al arrancar.
2. **Herramientas SQL** `search-menu` y `get-item-details`, con parámetros posicionales `$1`, `$2`
   (sentencias preparadas → sin inyección SQL).
3. **Modelo de embeddings** `gemini-embedding` (`gemini-embedding-001`, 3072 dimensiones, autenticación ADC).
4. **Búsqueda vectorial** `search-menu-by-description`: el parámetro tiene `embeddedBy`, así Toolbox
   convierte el texto en vector antes de ejecutar `ORDER BY description_embedding <=> $1`.
5. **Ingesta vectorial** `add-menu-item`: el parámetro `description_vector` usa `valueFromParam: description`
   + `embeddedBy`, así el LLM solo manda la descripción y Toolbox guarda texto y vector juntos.

Más detalle en [herramientas.md](herramientas.md).

## Paso 6 — Ejecutar el servidor MCP Toolbox

1. Verifiqué la carga con [`scripts/verify_seed.py`](../scripts/verify_seed.py):
   ```
   Menu Items: 15/15
   Embeddings: 15/15
   ✓ Database ready!
   ```
2. Arranqué Toolbox exportando las variables del `.env`:
   ```bash
   set -a; source .env; set +a
   ./toolbox --config tools.yaml --enable-api > logs/mcp_toolbox.log 2>&1 &
   ```
   En el log: `Initialized 1 sources`, `Initialized 1 embeddingModels`, `Initialized 4 tools`, `Server ready to serve!`.
3. Probé la API directamente:
   ```bash
   curl -s http://localhost:5000/api/toolset | uv run -m json.tool
   curl -s -X POST http://localhost:5000/api/tool/search-menu/invoke \
     -H "Content-Type: application/json" \
     -d '{"category": "Main Course", "cuisine_type": "Italian"}' | jq '.result | fromjson'
   ```
   Respuesta: *Margherita Pizza* y *Truffle Mushroom Risotto*.

## Paso 7 — Construir el agente ADK

```bash
uv add google-adk==1.29.0 toolbox-adk==1.0.0
uv run adk create restaurant_agent --model gemini-3.5-flash \
  --project ${GOOGLE_CLOUD_PROJECT} --region ${GOOGLE_CLOUD_LOCATION}
echo -e "\nTOOLBOX_URL=http://127.0.0.1:5000" >> restaurant_agent/.env
```

Reemplacé [`restaurant_agent/agent.py`](../restaurant_agent/agent.py): un `LlmAgent` con instrucciones de conserje
y `tools=[ToolboxToolset(TOOLBOX_URL)]`. **Cero código de base de datos**: el toolset descubre las 4 herramientas al arrancar.

Lo probé con la UI de desarrollo (`uv run adk web --allow_origins "regex:https://.*\.cloudshell\.dev"`,
vista previa web de Cloud Shell):

| Prompt | Herramienta que usó el agente | Resultado esperado |
|---|---|---|
| *What Italian dishes do you have?* | `search-menu` | Risotto de trufa, Margherita, Tiramisú |
| *Tell me about the Miso Glazed Black Cod* | `get-item-details` | Descripción, precio, etiquetas, disponibilidad |
| *I want something spicy and creamy* | `search-menu-by-description` | Chicken Tikka Masala, Lobster Bisque |
| *Something rich and chocolatey for dessert* | `search-menu-by-description` | Chocolate Lava Cake, Tiramisú |
| *I'm in the mood for something light and healthy* | `search-menu-by-description` | Pho Bo, Falafel Plate |
| *Add a new dish: 'Seared Duck Breast' …* | `add-menu-item` | Inserta el plato con su embedding |
| *Find me something with rich, gamey flavors and fruit sauce* | `search-menu-by-description` | Aparece *Seared Duck Breast* |

> Nota: la vista previa web en el puerto 8080 respondió *"Unable to forward your request to a backend"*,
> porque la UI de ADK corre en el **puerto 8000**; hay que elegir *Vista previa en el puerto 8000*.

## Paso 8 — Despliegue en Cloud Run

**Servicio Toolbox**
```bash
mkdir -p deploy-toolbox && cp toolbox tools.yaml deploy-toolbox/
# deploy-toolbox/Dockerfile: debian:bookworm-slim + binario + tools.yaml, puerto 8080
gcloud run deploy toolbox-service --source deploy-toolbox/ --region $REGION \
  --set-env-vars "DB_PASSWORD=$DB_PASSWORD,DB_INSTANCE=$DB_INSTANCE,DB_NAME=$DB_NAME,GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT,REGION=$REGION,GOOGLE_CLOUD_LOCATION=$GOOGLE_CLOUD_LOCATION" \
  --allow-unauthenticated --quiet > logs/deploy_toolbox.log 2>&1 &
TOOLBOX_URL=$(gcloud run services describe toolbox-service --region=$REGION --format='value(status.url)')
curl -s "$TOOLBOX_URL/api/toolset" | python3 -m json.tool | head -5
```

**Servicio del agente**
```bash
# Dockerfile: ghcr.io/astral-sh/uv:python3.12-trixie-slim, uv sync, adk web en 8080
gcloud run deploy restaurant-agent --source . --region $REGION \
  --set-env-vars "TOOLBOX_URL=$TOOLBOX_URL,GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT,GOOGLE_CLOUD_LOCATION=$GOOGLE_CLOUD_LOCATION,GOOGLE_GENAI_USE_VERTEXAI=TRUE" \
  --allow-unauthenticated --quiet
```

El mismo `agent.py` funciona en local y en la nube: solo cambia la variable `TOOLBOX_URL`.
Flujo en producción: **agente (Cloud Run) → Toolbox (Cloud Run) → Cloud SQL**.

## Paso 9 — Limpieza

```bash
# Opción 1 (recomendada): borrar el proyecto completo
gcloud projects delete $GOOGLE_CLOUD_PROJECT

# Opción 2: borrar solo los recursos
gcloud run services delete restaurant-agent --region=$REGION --quiet
gcloud run services delete toolbox-service --region=$REGION --quiet
gcloud sql instances delete restaurant-instance --quiet
gcloud artifacts repositories delete cloud-run-source-deploy --location=$REGION --quiet
```
