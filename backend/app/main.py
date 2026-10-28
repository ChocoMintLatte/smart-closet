import logging
from contextlib import asynccontextmanager
from pathlib import Path
from fastapi import FastAPI, Response, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from fastapi.responses import HTMLResponse, JSONResponse
from fastapi.exceptions import RequestValidationError

from app.core.config import settings
from app.core.database import init_db
from app.core.exceptions import AIException
from app.api.v1.router import api_router
from app.schemas.ai import HealthResponse
from app.services.background_removal import background_removal_service

logger = logging.getLogger(__name__)


class RequestSizeLimitMiddleware:
    """
    Limits incoming request payload at the ASGI level for AI endpoints.
    Protects against denial-of-service and memory exhaustion from oversized bodies.
    """
    def __init__(self, app, max_upload_size: int = 16 * 1024 * 1024, path_prefix: str = "/api/v1/ai"):
        self.app = app
        self.max_upload_size = max_upload_size
        self.path_prefix = path_prefix

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        path = scope.get("path", "")
        if not path.startswith(self.path_prefix):
            await self.app(scope, receive, send)
            return

        headers = dict(scope.get("headers", []))
        content_length_str = headers.get(b"content-length")
        if content_length_str:
            try:
                content_length = int(content_length_str.decode("latin1"))
                if content_length > self.max_upload_size:
                    response = JSONResponse(
                        status_code=413,
                        content={"detail": {"code": "IMAGE_TOO_LARGE", "message": "요청 크기가 16MB를 초과했습니다."}},
                    )
                    await response(scope, receive, send)
                    return
            except ValueError:
                pass

        total_bytes = 0

        async def limited_receive():
            nonlocal total_bytes
            message = await receive()
            if message["type"] == "http.request":
                body = message.get("body", b"")
                total_bytes += len(body)
                if total_bytes > self.max_upload_size:
                    raise AIException(
                        status_code=413,
                        code="IMAGE_TOO_LARGE",
                        message="요청 크기가 16MB를 초과했습니다.",
                    )
            return message

        try:
            await self.app(scope, limited_receive, send)
        except AIException as exc:
            response = JSONResponse(
                status_code=exc.status_code,
                content={"detail": {"code": exc.code, "message": exc.message}},
                headers=exc.headers,
            )
            await response(scope, receive, send)


@asynccontextmanager
async def lifespan(app: FastAPI):
    # In hybrid local-first mode, backend is primarily a stateless AI & weather worker.
    try:
        await init_db()
        logger.info("Database initialized (if configured).")
    except Exception as e:
        logger.info(f"Database init skipped (running in stateless AI worker mode): {e}")

    # Initialize rembg session once at startup and warm it up
    try:
        background_removal_service.initialize()
    except Exception as e:
        logger.error(f"Error during rembg initialization: {e}")

    yield


app = FastAPI(
    title=settings.PROJECT_NAME,
    openapi_url=f"{settings.API_V1_STR}/openapi.json",
    description="스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 무상태(Stateless) AI & 날씨 백엔드 API",
    version="2.0.0",
    lifespan=lifespan,
)

# ASGI Request Size Limit Middleware for AI endpoints
app.add_middleware(
    RequestSizeLimitMiddleware,
    max_upload_size=settings.AI_MAX_REQUEST_SIZE,
    path_prefix=f"{settings.API_V1_STR}/ai",
)

# CORS Middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.BACKEND_CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(AIException)
async def ai_exception_handler(request: Request, exc: AIException):
    return JSONResponse(
        status_code=exc.status_code,
        content={"detail": {"code": exc.code, "message": exc.message}},
        headers=exc.headers,
    )


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(request: Request, exc: RequestValidationError):
    if request.url.path.startswith(f"{settings.API_V1_STR}/ai"):
        return JSONResponse(
            status_code=422,
            content={"detail": {"code": "VALIDATION_ERROR", "message": "요청 형식이 올바르지 않습니다."}},
        )
    if request.url.path.startswith(f"{settings.API_V1_STR}/weather/current"):
        return JSONResponse(
            status_code=422,
            content={"detail": {"code": "INVALID_COORDINATES", "message": "유효하지 않은 위도·경도 좌표입니다."}},
        )
    return JSONResponse(
        status_code=422,
        content={"detail": exc.errors()},
    )


# Serve uploaded images statically (fallback)
upload_dir = Path(settings.UPLOAD_DIR)
upload_dir.mkdir(parents=True, exist_ok=True)
app.mount("/uploads", StaticFiles(directory=str(upload_dir)), name="uploads")

# Include API Router
app.include_router(api_router, prefix=settings.API_V1_STR)


@app.get("/")
async def root():
    return {
        "message": "Smart Digital Closet Stateless AI & Weather Worker is running",
        "docs_url": "/docs",
        "dashboard_url": "/dashboard",
        "version": "2.0.0",
        "architecture": "Hybrid Local-First",
    }


@app.get("/health", response_model=HealthResponse)
async def health_check():
    return background_removal_service.get_health_status()


@app.get("/dashboard", response_class=HTMLResponse)
async def get_dashboard():
    html_path = Path(__file__).parent / "templates" / "dashboard.html"
    if html_path.exists():
        return HTMLResponse(content=html_path.read_text(encoding="utf-8"))
    return HTMLResponse(content="<h1>Dashboard Template Not Found</h1>", status_code=404)


@app.get("/favicon.ico", include_in_schema=False)
async def favicon():
    # Return a clean SVG favicon (closet/hanger icon) to prevent 404 in logs
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><text y=".9em" font-size="90">👔</text></svg>'
    return Response(content=svg, media_type="image/svg+xml")
