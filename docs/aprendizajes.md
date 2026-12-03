# Aprendizajes

## Conceptos

- **MCP (Model Context Protocol):** protocolo abierto cliente-servidor para que los agentes descubran y usen
  herramientas externas. El agente es cliente MCP y Toolbox es servidor MCP.
- **MCP Toolbox for Databases:** servidor MCP de código abierto para bases de datos. Se encarga del pool de
  conexiones, las consultas parametrizadas, la autenticación y la observabilidad. Soporta más de 50 fuentes
  (AlloyDB, Spanner, BigQuery, Firestore, MySQL…).
- **RAG agéntico:** el modelo *decide* cuándo y cómo recuperar información (qué herramienta llamar y con qué
  parámetros), en lugar de un pipeline fijo de "buscar y luego responder".
- **Embeddings en la base de datos:** con `google_ml_integration`, la función SQL `embedding()` llama a Vertex AI
  desde PostgreSQL. Los vectores se generan donde viven los datos.
- **pgvector:** tipo `vector(n)` y operadores de distancia (`<=>` coseno, `<->` euclidiana, `<#>` producto interno).

## Detalles prácticos que me quedaron

- La integración de Cloud SQL con Vertex AI **necesita un tier con núcleo dedicado** (`db-custom-1-3840`);
  `db-f1-micro` y `db-g1-small` no sirven.
- Hay dos cosas distintas: la **bandera de instancia** `--enable-google-ml-integration` (deja que la VM llegue a
  Vertex AI) y la **extensión** `google_ml_integration` (hace disponible `embedding()` en esa base).
- La cuenta de servicio de la instancia necesita `roles/aiplatform.user`, y el permiso tarda en propagarse
  (por eso el `time.sleep(60)` antes de generar embeddings).
- La dimensión del modelo de embeddings en `tools.yaml` (3072) **tiene que coincidir** con la columna `vector(3072)`.
- Toolbox necesita las variables del `.env` exportadas al proceso hijo: `set -a; source .env; set +a`.
- En Cloud Shell, `adk web` necesita `--allow_origins "regex:https://.*\.cloudshell\.dev"` por CORS,
  y la vista previa web tiene que apuntar al **puerto 8000** (en el 8080 sale *Unable to forward your request to a backend*).
- El mismo código del agente sirve en local y en Cloud Run: solo cambia `TOOLBOX_URL`.

## Qué haría distinto en producción

- Contraseña de la base en **Secret Manager**, no en variables de entorno en texto plano.
- Quitar `--allow-unauthenticated` y autenticar las llamadas entre servicios (agente → Toolbox) con IAM.
- Servir el agente con `adk api_server` en lugar de `adk web` (la UI de desarrollo).
- Conectar Cloud Run a Cloud SQL con IP privada y un usuario de base con permisos mínimos, no `postgres`.
