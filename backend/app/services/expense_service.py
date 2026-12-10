from datetime import UTC, datetime

from sqlalchemy import delete, or_, select

from app.models.notification import Notification
from app.services.notifications import publish
from app.services.expense_details import ExpenseDetails

from app.core.exceptions import ConflictError, ForbiddenError, NotFoundError, RequestValidationError
from app.models.expense import Expense
from app.repositories.membership_repository import MembershipRepository
from app.schemas.expense import ExpenseRead
from app.services.permission_service import get_permission_breakdown


class ExpenseService(ExpenseDetails):
    def __init__(self, session, user, church_id):
        self.session = session
        self.user = user
        self.church_id = church_id
        membership = MembershipRepository(session).get_by_user_and_church(user.id, church_id)
        if not membership:
            raise ForbiddenError("교회 소속을 확인해 주세요.")
        self.church_name = membership.church.name
        access = get_permission_breakdown(membership)
        self.codes = access.effective_permissions
        self.can_create = "expense.create" in self.codes
        self.can_edit = ("expense.update" in self.codes or self.can_create) and (
            "expense.update" not in access.denied_permissions
        )
        self.approver = "expense.approve" in self.codes
        if not self.codes.intersection({"expense.view", "expense.create", "expense.update",
                                        "expense.approve"}):
            raise ForbiddenError("지출결의 권한이 없습니다.")

    def actions(self, row):
        own = row.author_id == self.user.id
        if own and row.status in ("draft", "rejected"):
            actions = ["edit"] if self.can_edit else []
            if self.can_create:
                actions.append("submit")
            return actions
        if row.status == "pending":
            if own and self.can_create:
                return ["withdraw"]
            if not own and self.approver:
                return ["approve", "reject"]
        return []

    def read(self, row):
        return ExpenseRead(**{key: getattr(row, key) for key in ExpenseRead.model_fields
                              if key not in ("actions", "church_name")},
                           church_name=self.church_name, actions=self.actions(row))

    def visible(self):
        own = Expense.author_id == self.user.id
        visible = or_(own, Expense.status != "draft") if self.approver else own
        return select(Expense).where(Expense.church_id == self.church_id, visible)

    def list(self, inbox, before, awaiting):
        query = self.visible()
        if awaiting:
            if not self.approver:
                raise ForbiddenError("지출결의 승인 권한이 없습니다.")
            query = query.where(Expense.status == "pending", Expense.author_id != self.user.id)
        if inbox:
            query = query.where(Expense.status != "draft")
        if before:
            query = query.where(Expense.id < before)
        return [self.read(row) for row in self.session.scalars(query.order_by(Expense.id.desc()).limit(30))]

    def locked(self, item_id, version, action):
        row = self.session.scalar(self.visible().where(Expense.id == item_id).with_for_update())
        if not row:
            raise NotFoundError("문서를 찾을 수 없습니다.")
        if row.version != version:
            raise ConflictError("문서가 변경되었습니다. 목록을 새로고침해 주세요.")
        if action not in self.actions(row):
            raise ForbiddenError("현재 문서에서 수행할 수 없는 작업입니다.")
        return row

    def create(self, body):
        if not self.can_create:
            raise ForbiddenError("지출결의 작성 권한이 없습니다.")
        row = Expense(church_id=self.church_id, author_id=self.user.id,
                      author_name=self.user.name, **self.document(body))
        self.session.add(row)
        self.session.commit()
        return self.read(row)

    def edit(self, item_id, body):
        row = self.locked(item_id, body.version, "edit")
        for key, value in self.document(body, row.items).items():
            setattr(row, key, value)
        row.version += 1
        self.session.commit()
        return self.read(row)

    def decide(self, item_id, body):
        row = self.locked(item_id, body.version, body.action)
        if body.action == "reject" and not body.comment:
            raise RequestValidationError("반려 사유를 입력해 주세요.")
        event = dict(action=body.action, actor=self.user.name, actor_id=self.user.id,
                     at=datetime.now(UTC).isoformat(), comment=body.comment, total=row.total)
        if body.action == "submit":
            event["document"] = dict(title=row.title, spent_on=row.spent_on.isoformat(),
                                     department=row.department, note=row.note, items=row.items, receipts=row.receipts)
        row.history = [*row.history, event]
        row.status = {"submit": "pending", "withdraw": "draft", "approve": "approved",
                      "reject": "rejected"}[body.action]
        row.version += 1
        # Replace stale requests and their queued deliveries in the same transaction.
        self.session.execute(delete(Notification).where(
            Notification.kind == "expense", Notification.source_id == row.id
        ))
        if body.action != "withdraw":
            publish(self.session, "expense", row)
        self.session.commit()
        return self.read(row)
