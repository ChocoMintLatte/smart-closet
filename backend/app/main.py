import logging
from contextlib import asynccontextmanager
from pathlib import Path
from fastapi import FastAPI, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from fastapi.responses import HTMLResponse

from app.core.config import settings
from app.core.database import init_db
from app.api.v1.router import api_router
from app.services.background_removal import background_removal_service

logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    # In hybrid local-first mode, backend is primarily a stateless AI & weather worker.
    try:
        await init_db()
        logger.info("Database initialized (if configured).")
    except Exception as e:
        logger.info(f"Database init skipped (running in stateless AI worker mode): {e}")

    # Ensure upload directory exists for static fallback
    Path(settings.UPLOAD_DIR).mkdir(parents=True, exist_ok=True)
    yield


app = FastAPI(
    title=settings.PROJECT_NAME,
    openapi_url=f"{settings.API_V1_STR}/openapi.json",
    description="스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 무상태(Stateless) AI & 날씨 백엔드 API",
    version="2.0.0",
    lifespan=lifespan,
)

# CORS Middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.BACKEND_CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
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


@app.get("/health")
async def health_check():
    return {
        "status": "healthy",
        "service": "smart-closet-ai-worker",
        "version": "2.0.0",
        "rembg_available": background_removal_service._rembg_available,
    }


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

