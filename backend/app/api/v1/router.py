from fastapi import APIRouter, Depends, HTTPException
from app.services import nas_settings

from app.api.v1 import (
    auth,
    audio,
    churches,
    expenses,
    health,
    live_broadcasts,
    memberships,
    nas,
    notices,
    notifications,
    popup_notices,
    users,
    videos,
    worship_schedules,
)

def legacy_media():
    # Retain development fixtures only. Old playback tokens must not bypass NAS rules.
    if nas_settings.location().exists() or nas_settings.defaults().app_env.lower() not in {'test','development'}:
        raise HTTPException(410, '앱을 업데이트한 후 영상·음성 폴더를 이용해주세요.')


router = APIRouter()
router.include_router(nas.router, prefix="/churches/{church_id}/nas", tags=["nas"])
router.include_router(health.router, tags=["health"])
router.include_router(auth.router, prefix="/auth", tags=["auth"])
router.include_router(users.router, prefix="/users", tags=["users"])
router.include_router(churches.router, prefix="/churches", tags=["churches"])
router.include_router(memberships.router, prefix="/memberships", tags=["memberships"])
router.include_router(
    notices.router,
    prefix="/churches/{church_id}/notices",
    tags=["notices"],
)
router.include_router(
    popup_notices.router,
    prefix="/churches/{church_id}/popup-notices",
    tags=["popup-notices"],
)
router.include_router(
    worship_schedules.router,
    prefix="/churches/{church_id}/worship-schedules",
    tags=["worship-schedules"],
)
router.include_router(
    live_broadcasts.router,
    prefix="/churches/{church_id}/live-broadcasts",
    tags=["live-broadcasts"],
)
router.include_router(
    videos.videos_router, dependencies=[Depends(legacy_media)],
    prefix="/churches/{church_id}/videos",
    tags=["videos"],
)
router.include_router(videos.playback_router, dependencies=[Depends(legacy_media)], prefix="", tags=["video-playback"])
router.include_router(
    videos.categories_router, dependencies=[Depends(legacy_media)],
    prefix="/churches/{church_id}/video-categories",
    tags=["video-categories"],
)
router.include_router(
    videos.collections_router, dependencies=[Depends(legacy_media)],
    prefix="/churches/{church_id}/video-collections",
    tags=["video-collections"],
)
router.include_router(notifications.router, prefix="/notifications", tags=["notifications"])
router.include_router(audio.router, dependencies=[Depends(legacy_media)], prefix="/churches/{church_id}/audio", tags=["audio"])
router.include_router(expenses.router, prefix="/churches/{church_id}/expenses", tags=["expenses"])
