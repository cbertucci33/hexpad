"""Warehouse inventory helpers."""


class Warehouse:
    def __init__(self, name):
        self.name = name
        self.stock = {}

    def receive(self, sku, quantity):
        if quantity <= 0:
            raise ValueError("quantity must be positive")
        self.stock[sku] = self.stock.get(sku, 0) + quantity

    def total(self, skus):
        return sum(self.stock.get(sku, 0) for sku in skus)


def summarize(warehouse, skus):
    return {
        "warehouse": warehouse.name,
        "total": warehouse.total(skus),
    }
