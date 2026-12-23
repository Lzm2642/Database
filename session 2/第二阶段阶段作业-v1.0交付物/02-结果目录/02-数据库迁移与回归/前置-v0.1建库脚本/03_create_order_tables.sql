/* ============================================================
   第三周 · 建表脚本 03：会员、员工与交易
   ------------------------------------------------------------
   负责人 ：组员 C
   数据库 ：HeyTeaStoreDB
   本文件表：member、employee、orders、order_item
   执行顺序：01 → 02 → 【03】 → 04 → 05 → 06 → 07 → 08
   依赖    ：本文件引用 A 负责的 product 表，
             请先执行 01_create_base_tables.sql 建好库和商品域的表。
   ------------------------------------------------------------
   【坑位提示】SQL Server 的 UNIQUE 约束把两个 NULL 视为「相同值」，
     因此「可空 + 唯一」的字段不能写成 UNIQUE 约束，
     否则第二行 NULL 就会被拒绝。必须改用「筛选唯一索引」：
         CREATE UNIQUE INDEX ... ON t(col) WHERE col IS NOT NULL;
     本文件涉及三处：orders.pickup_no、orders.platform_order_no、employee.phone
   ============================================================ */

USE HeyTeaStoreDB;
GO

/* ------------------------------------------------------------
   【必要设置】筛选唯一索引（CREATE UNIQUE INDEX ... WHERE ...）要求
   本会话的 QUOTED_IDENTIFIER 为 ON。
   SSMS 默认就是 ON，但 sqlcmd 默认是 OFF —— 不写这一句，
   用命令行跑会在下面的 CREATE INDEX 处报「SET 选项不正确」。
   显式写死，两种执行方式都能跑通。
   ------------------------------------------------------------ */
SET QUOTED_IDENTIFIER ON;
GO

/* ------------------------------------------------------------
   0. 清理旧表（按外码依赖的相反顺序删）
   ------------------------------------------------------------
   【为什么包在事务里】本脚本只清理自己负责的 4 张表，但 orders 被
   05 的 inventory_log、employee 被 05 的四张表引用。在已有库上重跑时，
   DROP orders / member / employee 会被外键挡住（错误 3726）。
   若不加事务，order_item 会先被删掉、后面几张大表没删成，留下
   删了一半的状态；包进事务后整段要么全成、要么全回滚。
   真正的重跑请先按 README 第五节删掉整个数据库，再从 01 重建。
   ------------------------------------------------------------ */
BEGIN TRY
    BEGIN TRANSACTION;

    IF OBJECT_ID('dbo.order_item', 'U') IS NOT NULL DROP TABLE dbo.order_item;
    IF OBJECT_ID('dbo.orders',     'U') IS NOT NULL DROP TABLE dbo.orders;
    IF OBJECT_ID('dbo.member',     'U') IS NOT NULL DROP TABLE dbo.member;
    IF OBJECT_ID('dbo.employee',   'U') IS NOT NULL DROP TABLE dbo.employee;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    PRINT N'03 的重建中止：本脚本要删的表仍被 05 的库存域表引用。请按 README 第五节先删库，再从 01 重跑。';
    THROW;
END CATCH;
GO

/* ------------------------------------------------------------
   1. 会员 member
   ------------------------------------------------------------ */
CREATE TABLE dbo.member (
    member_id     INT          IDENTITY(1,1) NOT NULL,
    phone         VARCHAR(11)  NOT NULL,
    member_name   NVARCHAR(30) NULL,
    points        INT          NOT NULL CONSTRAINT DF_member_points        DEFAULT 0,
    register_time DATETIME     NOT NULL CONSTRAINT DF_member_register_time DEFAULT GETDATE(),

    CONSTRAINT PK_member        PRIMARY KEY (member_id),
    CONSTRAINT UQ_member_phone  UNIQUE (phone),          -- 手机号非空，可用普通 UNIQUE
    CONSTRAINT CK_member_points CHECK (points >= 0)      -- 积分不为负
);
GO

/* ------------------------------------------------------------
   2. 员工 employee
   ------------------------------------------------------------ */
CREATE TABLE dbo.employee (
    employee_id   INT          IDENTITY(1,1) NOT NULL,
    employee_code VARCHAR(20)  NOT NULL,
    employee_name NVARCHAR(30) NOT NULL,
    role          NVARCHAR(10) NOT NULL,
    account_status NVARCHAR(10) NOT NULL CONSTRAINT DF_employee_account_status DEFAULT N'正常',
    phone         VARCHAR(11)  NULL,

    CONSTRAINT PK_employee             PRIMARY KEY (employee_id),
    CONSTRAINT UQ_employee_code        UNIQUE (employee_code),   -- 业务编号非空
    CONSTRAINT CK_employee_role        CHECK (role IN (N'店长', N'店员', N'库管员')),
    CONSTRAINT CK_employee_status      CHECK (account_status IN (N'正常', N'停用')),
    CONSTRAINT CK_employee_phone       CHECK (phone IS NULL OR LEN(phone) = 11)
);
GO

-- 联系电话可空，必须用筛选唯一索引而不是 UNIQUE 约束（见文件头说明）
CREATE UNIQUE INDEX UX_employee_phone
    ON dbo.employee (phone)
    WHERE phone IS NOT NULL;
GO

/* ------------------------------------------------------------
   3. 订单 orders
   ------------------------------------------------------------ */
CREATE TABLE dbo.orders (
    order_id         INT           IDENTITY(1,1) NOT NULL,
    order_no         VARCHAR(20)   NOT NULL,
    pickup_no        VARCHAR(10)   NULL,
    member_id        INT           NULL,
    source           NVARCHAR(10)  NOT NULL CONSTRAINT DF_orders_source DEFAULT N'到店',
    platform         NVARCHAR(10)  NULL,
    platform_order_no VARCHAR(40)  NULL,
    delivery_status  NVARCHAR(10)  NULL,
    amount           DECIMAL(10,2) NOT NULL CONSTRAINT DF_orders_amount DEFAULT 0.00,
    payment_method   NVARCHAR(10)  NULL,
    pay_time         DATETIME      NULL,
    status           NVARCHAR(10)  NOT NULL CONSTRAINT DF_orders_status DEFAULT N'排队中',
    order_time       DATETIME      NOT NULL CONSTRAINT DF_orders_order_time DEFAULT GETDATE(),
    make_start_time  DATETIME      NULL,
    finish_time      DATETIME      NULL,
    pickup_time      DATETIME      NULL,
    cancel_reason    NVARCHAR(50)  NULL,
    cancel_time      DATETIME      NULL,
    refund_amount    DECIMAL(10,2) NULL,
    remark           NVARCHAR(100) NULL,

    CONSTRAINT PK_orders          PRIMARY KEY (order_id),
    CONSTRAINT UQ_orders_order_no UNIQUE (order_no),      -- 订单号非空，普通 UNIQUE
    CONSTRAINT FK_orders_member   FOREIGN KEY (member_id) REFERENCES dbo.member(member_id),

    /* 枚举取值域 */
    CONSTRAINT CK_orders_source    CHECK (source IN (N'到店', N'外卖')),
    CONSTRAINT CK_orders_status    CHECK (status IN (N'排队中', N'制作中', N'已完成', N'已取消')),
    CONSTRAINT CK_orders_payment   CHECK (payment_method IS NULL
                                          OR payment_method IN (N'微信', N'支付宝', N'现金')),
    CONSTRAINT CK_orders_platform  CHECK (platform IS NULL OR platform IN (N'美团', N'饿了么')),
    CONSTRAINT CK_orders_delivery  CHECK (delivery_status IS NULL
                                          OR delivery_status IN (N'待配送', N'配送中', N'已送达')),

    /* 金额不为负 */
    CONSTRAINT CK_orders_amount    CHECK (amount >= 0),
    CONSTRAINT CK_orders_refund    CHECK (refund_amount IS NULL OR refund_amount >= 0),

    /* 核心业务规则：来源 与 平台 / 取餐号 / 配送 必须自洽 —— 第一周 §4.2 与规则 11
       三条分开写，演示「非法数据被拒」时报错信息能直接指认违反的是哪条规则；
       揉成一条的话只会提示「违反了 CHECK 约束」，看不出是哪一条。 */
    CONSTRAINT CK_orders_source_platform CHECK (
        (source = N'外卖' AND platform IS NOT NULL AND platform_order_no IS NOT NULL)
     OR (source = N'到店' AND platform IS NULL     AND platform_order_no IS NULL)
    ),

    /* 取餐号只属于到店单 */
    CONSTRAINT CK_orders_source_pickup CHECK (
        (source = N'到店' AND pickup_no IS NOT NULL)
     OR (source = N'外卖' AND pickup_no IS NULL)
    ),

    /* 配送信息只属于外卖单 */
    CONSTRAINT CK_orders_source_delivery CHECK (
        source = N'外卖' OR delivery_status IS NULL
    ),

    /* 核心业务规则：已取消的订单必须留下取消原因与取消时间 */
    CONSTRAINT CK_orders_cancel    CHECK (
        status <> N'已取消'
     OR (cancel_reason IS NOT NULL AND cancel_time IS NOT NULL)
    )
);
GO

-- 取餐号、平台订单号都可空，必须用筛选唯一索引（见文件头说明）
CREATE UNIQUE INDEX UX_orders_pickup_no
    ON dbo.orders (pickup_no)
    WHERE pickup_no IS NOT NULL;
GO

CREATE UNIQUE INDEX UX_orders_platform_order_no
    ON dbo.orders (platform_order_no)
    WHERE platform_order_no IS NOT NULL;
GO

/* ------------------------------------------------------------
   4. 订单明细 order_item
   ------------------------------------------------------------ */
CREATE TABLE dbo.order_item (
    order_item_id INT           IDENTITY(1,1) NOT NULL,
    order_id      INT           NOT NULL,
    product_id    INT           NOT NULL,
    quantity      INT           NOT NULL CONSTRAINT DF_order_item_quantity DEFAULT 1,
    unit_price    DECIMAL(10,2) NOT NULL,
    customization NVARCHAR(100) NULL,

    CONSTRAINT PK_order_item          PRIMARY KEY (order_item_id),
    CONSTRAINT FK_order_item_order    FOREIGN KEY (order_id)   REFERENCES dbo.orders(order_id),
    CONSTRAINT FK_order_item_product  FOREIGN KEY (product_id) REFERENCES dbo.product(product_id),

    CONSTRAINT CK_order_item_quantity CHECK (quantity > 0),        -- 数量必须为正
    CONSTRAINT CK_order_item_price    CHECK (unit_price >= 0)      -- 单价不为负
);
GO

/* ------------------------------------------------------------
   5. 自检：四张表是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 表名
FROM sys.tables
WHERE name IN ('member','employee','orders','order_item')
ORDER BY name;
-- 期望：4 行


