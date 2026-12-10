from app.models.operations import WebBroadcast
from app.services.web_broadcast import available
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.enums import LiveBroadcastStatus
from app.models.live_broadcast import LiveBroadcast


class LiveBroadcastRepository:
    def __init__(self, session: Session) -> None:
        self.session = session

    def list_for_church(self, church_id: int) -> list[LiveBroadcast]:
        return list(
            self.session.scalars(
                select(LiveBroadcast)
                .where(LiveBroadcast.church_id == church_id)
                .order_by(
                    LiveBroadcast.broadcast_date.desc(), LiveBroadcast.id.desc()
                )
            ).all()
        )

    def get_for_church(
        self, broadcast_id: int, church_id: int, *, for_update: bool = False
    ) -> LiveBroadcast | None:
        statement = (
            select(LiveBroadcast)
            .where(
                LiveBroadcast.id == broadcast_id,
                LiveBroadcast.church_id == church_id,
            )
        )
        if for_update:
            statement = statement.with_for_update()
        return self.session.scalar(statement)

    def has_other_live(self, church_id: int, exclude_id: int | None) -> bool:
        query = select(LiveBroadcast.id).where(
            LiveBroadcast.church_id == church_id,
            LiveBroadcast.status == LiveBroadcastStatus.LIVE,
        )
        if exclude_id is not None:
            query = query.where(LiveBroadcast.id != exclude_id)
        # Read the latest committed state even under MySQL REPEATABLE READ.
        return self.session.scalar(query.limit(1).with_for_update()) is not None

    def current(self, church_id: int) -> LiveBroadcast | None:
        bridge = self.session.get(WebBroadcast, church_id)
        if bridge and (not bridge.broadcast_id or not available(bridge, bridge.broadcast_id)):
            return None
        return self.session.scalar(
            select(LiveBroadcast)
            .where(
                LiveBroadcast.church_id == church_id,
                LiveBroadcast.status == LiveBroadcastStatus.LIVE,
            )
            .order_by(
                LiveBroadcast.broadcast_date.desc(),
                LiveBroadcast.id.desc(),
            )
            .limit(1)
        )

    def add(self, broadcast: LiveBroadcast) -> LiveBroadcast:
        self.session.add(broadcast)
        self.session.flush()
        return broadcast
