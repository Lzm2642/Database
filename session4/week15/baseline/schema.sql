/* 第 15 周基线占位测试库的最小业务表（仅 feature_dataset.sql 需要的列）。
   正式快照仍以第 12 周建库工具建立的 20 表测试库 / 正式库为准；
   上游 data/history_*.csv 与正式装载脚本入库后，本文件不参与正式结果。 */

CREATE TABLE dbo.category (
    category_id   INT          NOT NULL PRIMARY KEY,
    category_name NVARCHAR(30) NOT NULL
);
GO

CREATE TABLE dbo.product (
    product_id   INT          NOT NULL PRIMARY KEY,
    product_code VARCHAR(20)  NOT NULL UNIQUE,
    product_name NVARCHAR(50) NOT NULL,
    category_id  INT          NOT NULL REFERENCES dbo.category(category_id),
    price        DECIMAL(10,2) NOT NULL CHECK (price >= 0),
    status       NVARCHAR(10) NOT NULL
);
GO

CREATE TABLE dbo.orders (
    order_id   INT          NOT NULL PRIMARY KEY,
    order_no   VARCHAR(20)  NOT NULL UNIQUE,
    source     NVARCHAR(10) NOT NULL,
    amount     DECIMAL(12,2) NOT NULL CHECK (amount >= 0),
    status     NVARCHAR(10) NOT NULL CHECK (status IN (N'已完成', N'已取消')),
    order_time DATETIME     NOT NULL
);
GO

CREATE TABLE dbo.order_item (
    order_item_id INT          NOT NULL PRIMARY KEY,
    order_id      INT          NOT NULL REFERENCES dbo.orders(order_id),
    product_id    INT          NOT NULL REFERENCES dbo.product(product_id),
    quantity      INT          NOT NULL CHECK (quantity > 0),
    unit_price    DECIMAL(10,2) NOT NULL CHECK (unit_price >= 0)
);
GO

CREATE TABLE dbo.inventory (
    material_id  INT NOT NULL PRIMARY KEY,
    quantity     INT NOT NULL CHECK (quantity >= 0),
    safety_stock INT NOT NULL CHECK (safety_stock >= 0)
);
GO

INSERT INTO dbo.category (category_id, category_name) VALUES
    (1, N'芝士茶'), (2, N'水果茶'), (3, N'纯茶'), (4, N'奶茶'), (5, N'抹茶');
GO
