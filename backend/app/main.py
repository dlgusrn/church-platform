from contextlib import asynccontextmanager
import os
from pathlib import Path
from fastapi.responses import RedirectResponse

from fastapi.staticfiles import StaticFiles

from fastapi import FastAPI, Request, status
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError as InputError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.router import api_router
from app.core.config import get_settings
from app.core.exceptions import (
    ApplicationError,
    AuthenticationError,
    ConflictError,
    ForbiddenError,
    NotFoundError,
    RequestValidationError,
    PopupNoticeOverlapError,
)
from app.services.video_sources.synology.client import close_shared_playback_connections


class AdminFiles(StaticFiles):
    async def get_response(self, path, scope):
        if path in ("", ".", "index.html") and os.getenv("SKY_ADMIN_REDIRECT") == "1":
            return RedirectResponse("https://live.sky0808.net/admin/", status_code=302,
                                    headers={"Cache-Control": "no-store"})
        response = await super().get_response(path, scope)
        response.headers.update({
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "no-referrer",
            "Content-Security-Policy": (
                "default-src 'self'; frame-src https://www.youtube-nocookie.com; img-src 'self' blob:; object-src 'none'; "
                "base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
            ),
        })
        return response


@asynccontextmanager
async def lifespan(_: FastAPI):
    try:
        yield
    finally:
        await close_shared_playback_connections()


def create_app() -> FastAPI:
    settings = get_settings()
    application = FastAPI(title=settings.app_name, version="1.0.0", lifespan=lifespan)

    if settings.cors_origin_list:
        application.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origin_list,
            allow_credentials=True,
            allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
            allow_headers=["Authorization", "Content-Type"],
        )

    application.include_router(api_router)
    application.mount("/admin", AdminFiles(directory=Path(__file__).parent / "admin_web", html=True))
    register_exception_handlers(application)
    return application


def register_exception_handlers(application: FastAPI) -> None:
    @application.exception_handler(InputError)
    async def validation_error(request: Request, exc: InputError) -> JSONResponse:
        # Validation errors can contain the entire submitted account form.
        if request.url.path.endswith("/nas") or request.url.path.startswith(("/api/v1/auth/", "/api/v1/notifications/")) or request.url.path in {
            "/api/v1/users/me", "/api/v1/users/me/password",
        }:
            errors = [
                {key: error[key] for key in ("loc", "msg", "type")}
                for error in exc.errors()
            ]
            return JSONResponse(status_code=422, content={"detail": errors})
        return await request_validation_exception_handler(request, exc)


    @application.exception_handler(ApplicationError)
    async def handle_application_error(
        _request: Request, exc: ApplicationError
    ) -> JSONResponse:
        response_status = status.HTTP_400_BAD_REQUEST
        headers: dict[str, str] | None = None
        if isinstance(exc, ConflictError):
            response_status = status.HTTP_409_CONFLICT
        elif isinstance(exc, AuthenticationError):
            response_status = status.HTTP_401_UNAUTHORIZED
            headers = {"WWW-Authenticate": "Bearer"}
        elif isinstance(exc, NotFoundError):
            response_status = status.HTTP_404_NOT_FOUND
        elif isinstance(exc, ForbiddenError):
            response_status = status.HTTP_403_FORBIDDEN
        elif isinstance(exc, RequestValidationError):
            response_status = status.HTTP_422_UNPROCESSABLE_CONTENT
        content = {"detail": str(exc)}
        if isinstance(exc, PopupNoticeOverlapError):
            content["code"] = exc.code
        return JSONResponse(
            status_code=response_status,
            content=content,
            headers=headers,
        )


app = create_app()
