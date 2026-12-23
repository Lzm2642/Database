/* 第 15 周上游历史数据（data/history_*.csv）装载用的最小业务表。
   与王鹏杰 tools/load_history.py 的 DDL 对齐（product/orders/order_item/inventory）。
   仅用于一次性测试库 HeyTeaStoreDB_W15Test_<12hex>，不用于正式库。 */

CREATE TABLE dbo.product (
    product_id   INT           NOT NULL PRIMARY KEY,
    product_code VARCHAR(20)   NOT NULL UNIQUE,
    product_name NVARCHAR(100) NOT NULL,
    category_id  INT           NOT NULL,
    price        DECIMAL(10,2) NOT NULL CHECK (price > 0),
    status       NVARCHAR(20)  NOT NULL
);
GO

CREATE TABLE dbo.orders (
    order_id        INT           NOT NULL PRIMARY KEY,
    order_no        VARCHAR(20)   NOT NULL UNIQUE,
    member_id       INT           NULL,
    source          NVARCHAR(20)  NOT NULL,
    amount          DECIMAL(10,2) NOT NULL CHECK (amount > 0),
    status          NVARCHAR(20)  NOT NULL CHECK (status IN (N'已完成', N'已取消')),
    order_time      DATETIME      NOT NULL,
    original_amount DECIMAL(10,2) NOT NULL,
    discount_rate   DECIMAL(5,4)  NOT NULL,
    discount_amount DECIMAL(10,2) NOT NULL,
    CHECK (original_amount - discount_amount = amount)
);
GO

CREATE TABLE dbo.order_item (
    order_item_id INT           NOT NULL IDENTITY(1,1) PRIMARY KEY,
    order_id      INT           NOT NULL REFERENCES dbo.orders(order_id),
    product_id    INT           NOT NULL REFERENCES dbo.product(product_id),
    quantity      INT           NOT NULL CHECK (quantity > 0),
    unit_price    DECIMAL(10,2) NOT NULL CHECK (unit_price > 0),
    UNIQUE (order_id, product_id)
);
GO

CREATE TABLE dbo.inventory (
    snapshot_date DATE          NOT NULL,
    material_id   INT           NOT NULL,
    quantity      DECIMAL(10,2) NOT NULL CHECK (quantity >= 0),
    safety_stock  DECIMAL(10,2) NOT NULL CHECK (safety_stock > 0),
    PRIMARY KEY (snapshot_date, material_id)
);
GO
