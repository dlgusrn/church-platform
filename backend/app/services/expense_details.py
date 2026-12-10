from datetime import date
from io import BytesIO

from PIL import Image, ImageOps
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.core.exceptions import ConflictError, ForbiddenError, NotFoundError, RequestValidationError
from app.models.expense import Expense, ExpenseCategory, Receipt
from app.services.media_storage import MAX_IMAGE_BYTES


def receipt_jpeg(data):
    if not data or len(data) > MAX_IMAGE_BYTES:
        raise RequestValidationError("영수증은 5MB 이하 이미지로 첨부해 주세요.")
    try:
        with Image.open(BytesIO(data), formats=("JPEG", "PNG", "WEBP")) as image:
            if image.width * image.height > 16_000_000 or max(image.size) > 4096:
                raise ValueError()
            clean = ImageOps.exif_transpose(image).convert("RGB")
            clean.thumbnail((2200, 2200))
            output = BytesIO()
            clean.save(output, format="JPEG", quality=88)
            return output.getvalue()
    except (OSError, ValueError, Image.DecompressionBombError) as exc:
        raise RequestValidationError("영수증 이미지를 확인해 주세요.") from exc


class ExpenseDetails:
    def categories(self):
        return self.session.scalars(select(ExpenseCategory).filter_by(
            church_id=self.church_id).order_by(ExpenseCategory.name)).all()

    def save_category(self, body, category_id=None):
        if "church.manage" not in self.codes:
            raise ForbiddenError("교회 관리 권한이 필요합니다.")
        if category_id is None:
            category = ExpenseCategory(church_id=self.church_id)
            self.session.add(category)
        else:
            category = self.session.get(ExpenseCategory, category_id)
            if not category or category.church_id != self.church_id:
                raise NotFoundError("항목을 찾을 수 없습니다.")
        category.name, category.active = body.name, body.active
        try:
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            raise ConflictError("이미 등록된 항목입니다.") from exc
        return category

    def document(self, body, previous=()):
        values = body.model_dump(exclude={"version"})
        categories = {c.id: c for c in self.categories()}
        old = {line.get("category_id") for line in previous}
        for line in values["items"]:
            key = line.get("category_id")
            category = categories.get(key)
            if key and (not category or (not category.active and key not in old)):
                raise RequestValidationError("지출 항목을 다시 선택해 주세요.")
            line["category"] = category.name if category else ""
        return values

    def monthly(self, year, month):
        start = date(year, month, 1)
        end = date(year + (month == 12), month % 12 + 1, 1)
        query = select(Expense.items).where(
            Expense.church_id == self.church_id, Expense.status == "approved",
            Expense.spent_on >= start, Expense.spent_on < end,
        )
        if not self.approver:
            query = query.where(Expense.author_id == self.user.id)
        amounts = {}
        count = 0
        for items in self.session.scalars(query).yield_per(100):
            count += 1
            for item in items:
                name = item.get("category") or "미분류"
                amounts[name] = amounts.get(name, 0) + item["amount"]
        return dict(scope="church" if self.approver else "mine", count=count,
                    total=sum(amounts.values()), categories=dict(sorted(amounts.items())))

    def get_document(self, item_id):
        row = self.session.scalar(self.visible().where(Expense.id == item_id))
        if not row:
            raise NotFoundError("문서를 찾을 수 없습니다.")
        return row

    def attach(self, item_id, version, data):
        row = self.locked(item_id, version, "edit")
        if len(row.receipts) >= 10:
            raise RequestValidationError("영수증은 최대 10장까지 첨부할 수 있습니다.")
        row.attachments.append(Receipt(image=receipt_jpeg(data)))
        row.version += 1
        self.session.commit()
        return self.read(row)

    def receipt(self, row, receipt_id):
        for receipt in row.attachments:
            if receipt.id == receipt_id:
                return receipt
        raise NotFoundError("영수증을 찾을 수 없습니다.")

    def remove_receipt(self, item_id, version, receipt_id):
        row = self.locked(item_id, version, "edit")
        receipt = self.receipt(row, receipt_id)
        if not receipt.active:
            raise NotFoundError("이미 제외된 영수증입니다.")
        receipt.active = False
        if not any(receipt_id in e.get("document", {}).get("receipts", []) for e in row.history):
            self.session.delete(receipt)
        row.version += 1
        self.session.commit()
        return self.read(row)
