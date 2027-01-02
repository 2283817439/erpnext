import frappe
from frappe.model.document import Document


class PanhubPallet(Document):
    def validate(self):
        self.total_weight_kg = (self.bag_count or 0) * (self.bag_weight_kg or 0)
