# Dockerfile
FROM ghcr.io/astral-sh/uv:python3.12-trixie-slim
WORKDIR /app
COPY pyproject.toml ./
COPY uv.lock ./
RUN uv sync --no-dev --no-install-project
COPY restaurant_agent/ restaurant_agent/
EXPOSE 8080
CMD ["uv", "run", "--no-sync", "adk", "web", "--host", "0.0.0.0", "--port", "8080"]
