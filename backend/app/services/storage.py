import os
import uuid
import aiofiles
from pathlib import Path
from fastapi import UploadFile

from app.core.config import settings


class StorageService:
    def __init__(self):
        self.upload_dir = Path(settings.UPLOAD_DIR)
        self.upload_dir.mkdir(parents=True, exist_ok=True)

    async def save_upload_file(self, file: UploadFile, prefix: str = "img") -> str:
        """Uploads a file to local storage and returns its relative URL."""
        extension = Path(file.filename or "").suffix or ".jpg"
        unique_name = f"{prefix}_{uuid.uuid4().hex[:12]}{extension}"
        dest_path = self.upload_dir / unique_name

        async with aiofiles.open(dest_path, "wb") as buffer:
            while content := await file.read(1024 * 1024):  # 1MB chunks
                await buffer.write(content)
        
        await file.seek(0)
        return f"/uploads/{unique_name}"

    async def save_bytes(self, data: bytes, extension: str = ".png", prefix: str = "clean") -> str:
        """Saves raw bytes (e.g., rembg output) and returns relative URL."""
        unique_name = f"{prefix}_{uuid.uuid4().hex[:12]}{extension}"
        dest_path = self.upload_dir / unique_name

        async with aiofiles.open(dest_path, "wb") as buffer:
            await buffer.write(data)

        return f"/uploads/{unique_name}"

    def get_full_url(self, relative_path: str) -> str:
        if not relative_path:
            return ""
        if relative_path.startswith("http://") or relative_path.startswith("https://"):
            return relative_path
        return f"{settings.BASE_URL}{relative_path}"


storage_service = StorageService()
