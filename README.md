# 🍽️ Foodie Finds — RAG agéntico con ADK, MCP Toolbox y Cloud SQL

Práctica del codelab de Google
**[Base de datos como herramienta: RAG agente con ADK, MCP Toolbox y Cloud SQL](https://codelabs.developers.google.com/agentic-rag-toolbox-cloudsql?hl=es-419)**,
hecha en Google Cloud Shell el 2 de diciembre de 2026.

✅ **Resultado:** base de datos con 15 platos y 15 embeddings, MCP Toolbox con 4 herramientas, agente probado en local
y los dos servicios (`toolbox-service` y `restaurant-agent`) desplegados en Cloud Run. Al terminar borré todos los recursos. Ver [docs/resultados.md](docs/resultados.md).

Construí un **conserje de restaurante**: un agente de IA (Gemini + Google ADK) que ayuda a explorar el menú,
da detalles de cada plato, recomienda platos a partir de descripciones en lenguaje natural
(*"quiero algo picante y cremoso"*) y agrega platos nuevos. El agente **no tiene ni una línea de código de base de datos**:
todas las consultas están declaradas en un archivo YAML y las sirve **MCP Toolbox for Databases**,
que habla con **Cloud SQL para PostgreSQL** con **pgvector**.

## Arquitectura

```mermaid
flowchart LR
    U["👤 Comensal"] -->|chat| A["Agente ADK<br/>gemini-3.5-flash<br/>Cloud Run"]
    A -->|"MCP / HTTP<br/>ToolboxToolset"| T["MCP Toolbox for Databases<br/>tools.yaml<br/>Cloud Run"]
    T -->|"SQL parametrizado"| DB[("Cloud SQL PostgreSQL 17<br/>pgvector + google_ml_integration")]
    T -->|"embeddings de la consulta"| E["Vertex AI<br/>gemini-embedding-001"]
    DB -->|"embedding() en SQL"| E
```

| Capa | Tecnología | Qué hace |
|---|---|---|
| Agente | Google ADK (`google-adk 1.29.0`), Gemini `gemini-3.5-flash` | Entiende al usuario y decide qué herramienta usar |
| Conector | `toolbox-adk 1.0.0` (`ToolboxToolset`) | Carga las herramientas del servidor Toolbox al arrancar |
| Servidor MCP | MCP Toolbox for Databases v1.1.0 | Ejecuta las herramientas declaradas en `tools.yaml` y genera embeddings |
| Datos | Cloud SQL PostgreSQL 17 + `pgvector` + `google_ml_integration` | Guarda el menú y los vectores de 3072 dimensiones |
| Embeddings | Vertex AI `gemini-embedding-001` | Convierte texto en vectores para la búsqueda semántica |
| Despliegue | Cloud Run, Cloud Build, Artifact Registry | Dos servicios: `toolbox-service` y `restaurant-agent` |

## Las 4 herramientas del agente (`tools.yaml`)

| Herramienta | Tipo | Ejemplo de pregunta |
|---|---|---|
| `search-menu` | SQL con filtros (categoría, cocina) | *What Italian dishes do you have?* |
| `get-item-details` | SQL por nombre o cocina | *Tell me about the Miso Glazed Black Cod* |
| `search-menu-by-description` | Búsqueda vectorial (`<=>`, distancia coseno) | *I want something spicy and creamy* |
| `add-menu-item` | INSERT con embedding automático (`valueFromParam` + `embeddedBy`) | *Add a new dish: 'Seared Duck Breast'…* |

Detalle de cada una en [docs/herramientas.md](docs/herramientas.md).

## Estructura del repositorio

```
.
├── README.md
├── docs/
│   ├── paso-a-paso.md        # Bitácora de todo lo que hice, paso por paso
│   ├── herramientas.md       # Cómo funciona cada herramienta de tools.yaml
│   ├── resultados.md         # Lo que salió en mi ejecución (logs reales)
│   └── aprendizajes.md       # Conceptos clave y notas personales
├── scripts/
│   ├── setup_database.sh     # Crea la instancia Cloud SQL, permisos IAM y la base de datos
│   ├── setup_db.py           # Crea la tabla, carga 15 platos y genera embeddings en SQL
│   └── verify_seed.py        # Verifica 15/15 platos y 15/15 embeddings
├── tools.yaml                # Fuente, modelo de embeddings y 4 herramientas (MCP Toolbox)
├── restaurant_agent/
│   ├── __init__.py
│   ├── agent.py              # LlmAgent + ToolboxToolset (sin código de BD)
│   └── .env.example
├── deploy-toolbox/Dockerfile # Imagen del servidor Toolbox para Cloud Run
├── Dockerfile                # Imagen del agente ADK para Cloud Run
├── .dockerignore
├── pyproject.toml / uv.lock # Dependencias fijadas con uv (Python 3.12)
└── .env.example
```

## Cómo reproducirlo

Requisitos: proyecto de Google Cloud con facturación, Cloud Shell (o `gcloud` + `uv` en local).

```bash
# 1. Variables
cp .env.example .env        # completa GOOGLE_CLOUD_PROJECT y DB_PASSWORD
source .env
gcloud config set project $GOOGLE_CLOUD_PROJECT

# 2. APIs
gcloud services enable aiplatform.googleapis.com sqladmin.googleapis.com \
  compute.googleapis.com run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com

# 3. Dependencias y base de datos (la instancia tarda 5-10 min)
uv sync
mkdir -p logs
bash scripts/setup_database.sh > logs/database_setup.log 2>&1 &
uv run scripts/verify_seed.py        # espera: Menu Items 15/15, Embeddings 15/15

# 4. MCP Toolbox en local
curl -O https://storage.googleapis.com/mcp-toolbox-for-databases/v1.1.0/linux/amd64/toolbox
chmod +x toolbox
set -a; source .env; set +a
./toolbox --config tools.yaml --enable-api > logs/mcp_toolbox.log 2>&1 &
curl -s http://localhost:5000/api/toolset | python3 -m json.tool

# 5. Agente en local
cp restaurant_agent/.env.example restaurant_agent/.env
uv run adk web --allow_origins "regex:https://.*\.cloudshell\.dev"
```

Para desplegar en Cloud Run y para limpiar los recursos, ver [docs/paso-a-paso.md](docs/paso-a-paso.md#paso-8--despliegue-en-cloud-run).

> ⚠️ **Costos:** la instancia Cloud SQL `db-custom-1-3840` cobra mientras esté encendida.
> Al terminar, borra el proyecto o los recursos (sección *Limpieza*).

> 🔐 **Seguridad:** `.env` no se sube al repo. La contraseña de la base de datos del codelab es solo de práctica;
> en producción va en Secret Manager, y los servicios de Cloud Run no deberían ser públicos (`--allow-unauthenticated`).

## Créditos

El código base viene del codelab oficial de Google
([Agentic RAG con ADK, MCP Toolbox y Cloud SQL](https://codelabs.developers.google.com/agentic-rag-toolbox-cloudsql)).
La documentación, organización y notas son mías como parte de mi práctica.
