import asyncio
from contextlib import asynccontextmanager, suppress

from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

from app.api.v1.auth import router as v1_auth_router
from app.api.v1.contacts import router as v1_contacts_router
from app.api.v1.devices import router as v1_devices_router
from app.api.v1.emergencies import router as v1_emergencies_router
from app.api.v1.health import router as v1_health_router
from app.api.v1.journeys import router as v1_journeys_router
from app.core.config import settings
from app.services.journey_monitor import run_journey_overdue_monitor


@asynccontextmanager
async def lifespan(app: FastAPI):
    stop_event = asyncio.Event()
    monitor_task: asyncio.Task | None = None

    if settings.ENABLE_JOURNEY_MONITOR:
        monitor_task = asyncio.create_task(
            run_journey_overdue_monitor(
                stop_event=stop_event,
                interval_seconds=settings.JOURNEY_MONITOR_INTERVAL_SECONDS,
            )
        )

    try:
        yield
    finally:
        stop_event.set()
        if monitor_task is not None:
            monitor_task.cancel()
            with suppress(asyncio.CancelledError):
                await monitor_task


def create_app() -> FastAPI:
    app = FastAPI(
        title=settings.APP_NAME,
        version="1.0.0",
        docs_url=settings.DOCS_URL,
        openapi_url=settings.OPENAPI_URL,
        redoc_url=None,
        lifespan=lifespan,
    )

    # Global Exception Handler
    @app.exception_handler(Exception)
    async def global_exception_handler(request: Request, exc: Exception):
        return JSONResponse(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            content={
                "status": "error",
                "message": "An unexpected server error occurred.",
                "details": str(exc) if settings.DEBUG else None,
            },
        )

    # Root Endpoint
    @app.get("/", tags=["Root"])
    async def root():
        return {
            "name": settings.APP_NAME,
            "status": "online",
            "environment": settings.APP_ENV,
            "docs_url": settings.DOCS_URL,
        }

    # Root Health Endpoint
    @app.get("/health", tags=["Health"])
    async def health_check():
        return {
            "status": "healthy",
            "service": settings.APP_NAME,
        }

    # API v1 Routers
    app.include_router(v1_health_router, prefix=settings.API_V1_PREFIX)
    app.include_router(v1_auth_router, prefix=f"{settings.API_V1_PREFIX}/auth")
    app.include_router(v1_contacts_router, prefix=f"{settings.API_V1_PREFIX}/contacts")
    app.include_router(v1_emergencies_router, prefix=f"{settings.API_V1_PREFIX}/emergencies")
    app.include_router(v1_journeys_router, prefix=f"{settings.API_V1_PREFIX}/journeys")
    app.include_router(v1_devices_router, prefix=f"{settings.API_V1_PREFIX}/devices")

    return app


app = create_app()

if __name__ == "__main__":
    import uvicorn

    uvicorn.run("app.main:app", host=settings.HOST, port=settings.PORT, reload=settings.DEBUG)
