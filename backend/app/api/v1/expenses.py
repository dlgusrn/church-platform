from typing import Annotated

from fastapi import APIRouter, Depends, Query, Response, UploadFile

from app.services.media_storage import MAX_IMAGE_BYTES

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.schemas.expense import CategoryInput, CategoryRead, Decision, Document, ExpenseRead, Revision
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


@router.get("/categories")
def categories(expenses: Expenses) -> list[CategoryRead]:
    return expenses.categories()


@router.post("/categories", status_code=201)
def add_category(body: CategoryInput, expenses: Expenses) -> CategoryRead:
    return expenses.save_category(body)


@router.patch("/categories/{category_id}")
def edit_category(category_id: int, body: CategoryInput, expenses: Expenses) -> CategoryRead:
    return expenses.save_category(body, category_id)


@router.get("/monthly")
def monthly(expenses: Expenses, year: int = Query(ge=1900, le=2100), month: int = Query(ge=1, le=12)):
    return expenses.monthly(year, month)


@router.get("/{item_id}")
def detail(item_id: int, expenses: Expenses) -> ExpenseRead:
    return expenses.read(expenses.get_document(item_id))


@router.put("/{item_id}/receipts")
def attach(item_id: int, version: int, image: UploadFile, expenses: Expenses) -> ExpenseRead:
    return expenses.attach(item_id, version, image.file.read(MAX_IMAGE_BYTES + 1))


@router.get("/{item_id}/receipts/{receipt_id}")
def image(item_id: int, receipt_id: int, expenses: Expenses):
    receipt = expenses.receipt(expenses.get_document(item_id), receipt_id)
    return Response(receipt.image, media_type="image/jpeg", headers={"Cache-Control": "private, no-store"})


@router.delete("/{item_id}/receipts/{receipt_id}")
def remove(item_id: int, receipt_id: int, version: int, expenses: Expenses) -> ExpenseRead:
    return expenses.remove_receipt(item_id, version, receipt_id)


@router.patch("/{item_id}")
def edit(item_id: int, body: Revision, expenses: Expenses) -> ExpenseRead:
    return expenses.edit(item_id, body)


@router.post("/{item_id}/actions")
def decide(item_id: int, body: Decision, expenses: Expenses) -> ExpenseRead:
    return expenses.decide(item_id, body)
