from collections import defaultdict

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.user import User
from app.schemas.user import UserResponse


def suffix(position: int) -> str:
    result = ""
    while position:
        position, digit = divmod(position - 1, 26)
        result = chr(65 + digit) + result
    return result


def display_names(session: Session, ids) -> dict[int, str]:
    # Rank across all accounts, even when the caller displays one church or page.
    ids = set(ids)
    if not ids:
        return {}
    names = select(User.name).where(User.id.in_(ids))
    groups = defaultdict(list)
    for uid, name in session.execute(
        select(User.id, User.name).where(User.name.in_(names)).order_by(User.created_at, User.id)
    ):
        groups[name].append(uid)
    return {
        uid: name + (suffix(i) if len(group) > 1 else "")
        for name, group in groups.items()
        for i, uid in enumerate(group, 1) if uid in ids
    }


def profile(session: Session, user: User) -> UserResponse:
    result = UserResponse.model_validate(user)
    result.display_name = display_names(session, [user.id])[user.id]
    return result
