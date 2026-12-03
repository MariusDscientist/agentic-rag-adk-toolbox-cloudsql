# Las herramientas de `tools.yaml`

MCP Toolbox lee [`tools.yaml`](../tools.yaml) al arrancar. Cada documento YAML tiene `kind` (qué es),
`name` (cómo se llama) y `type` (qué backend usa). Las variables `${VAR}` salen del entorno.

## Recursos

| kind | name | type | Para qué |
|---|---|---|---|
| `source` | `restaurant-db` | `cloud-sql-postgres` | Conexión a Cloud SQL (usa el Cloud SQL Connector por dentro) |
| `embeddingModel` | `gemini-embedding` | `gemini` | `gemini-embedding-001`, 3072 dimensiones, autenticación ADC |
| `tool` | `search-menu` | `postgres-sql` | Filtro por categoría y tipo de cocina |
| `tool` | `get-item-details` | `postgres-sql` | Ficha completa de un plato |
| `tool` | `search-menu-by-description` | `postgres-sql` | Búsqueda semántica con pgvector |
| `tool` | `add-menu-item` | `postgres-sql` | Inserción con embedding automático |

## 1. `search-menu`
```sql
WHERE ($1 = '' OR LOWER(category) = LOWER($1))
  AND ($2 = '' OR LOWER(cuisine_type) LIKE '%' || LOWER($2) || '%')
```
Un parámetro vacío (`''`) significa "todos". Devuelve hasta 10 platos ordenados por nombre.

## 2. `get-item-details`
Busca por coincidencia parcial en el nombre **o** en el tipo de cocina y devuelve también la descripción larga.

## 3. `search-menu-by-description` — búsqueda vectorial
```yaml
parameters:
  - name: search_query
    embeddedBy: gemini-embedding
```
```sql
ORDER BY description_embedding <=> $1   -- distancia coseno de pgvector
LIMIT 5
```
El agente manda texto (*"algo picante y cremoso"*); Toolbox lo convierte en vector con Gemini y la base
devuelve los 5 platos con la descripción más parecida. Menor distancia = más parecido.

## 4. `add-menu-item` — ingesta vectorial
```yaml
  - name: description_vector
    valueFromParam: description   # copia el valor del parámetro description
    embeddedBy: gemini-embedding  # y lo convierte en vector antes del INSERT
```
El LLM **no ve** este parámetro. Con una sola llamada se guardan la descripción y su embedding,
así el plato nuevo aparece de inmediato en la búsqueda semántica.

## ¿Por qué así y no con código en el agente?

- **Desacople:** cambiar una consulta es editar `tools.yaml` y reiniciar Toolbox; el agente no se vuelve a desplegar.
- **Seguridad:** todas las sentencias son preparadas con parámetros posicionales → sin inyección SQL.
- **Reutilización:** el mismo servidor MCP sirve a ADK, LangGraph, LlamaIndex o cualquier cliente MCP.
- **Embeddings sin código:** `embeddedBy` y `valueFromParam` sacan del agente toda la lógica de vectores.
