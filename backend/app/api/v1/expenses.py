from typing import Annotated

from fastapi import APIRouter, Depends, Query

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.schemas.expense import Decision, Document, ExpenseRead, Revision
from app.services.expense_service import ExpenseService

router = APIRouter()


def service(church_id: int, current_user: CurrentUser, session: DatabaseSession):
    return ExpenseService(session, current_user, church_id)


Expenses = Annotated[ExpenseService, Depends(service)]


@router.get("")
def documents(expenses: Expenses, inbox: bool = False, awaiting: bool = False,
              before: int | None = Query(None, gt=0)) -> list[ExpenseRead]:
    return expenses.list(inbox, before, awaiting)


@router.post("", status_code=201)
def create(body: Document, expenses: Expenses) -> ExpenseRead:
    return expenses.create(body)


@router.patch("/{item_id}")
def edit(item_id: int, body: Revision, expenses: Expenses) -> ExpenseRead:
    return expenses.edit(item_id, body)


@router.post("/{item_id}/actions")
def decide(item_id: int, body: Decision, expenses: Expenses) -> ExpenseRead:
    return expenses.decide(item_id, body)
