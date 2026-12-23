/* 临时副本专用商品：W13-P6每单P6；W13-P2每单P2。不改原有商品配方。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
IF EXISTS(SELECT 1 FROM dbo.orders WHERE order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT'))
 THROW 54450,N'请先清理实验订单并重置',1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id=2)<>10
 THROW 54450,N'P基线须为10',1;
BEGIN TRY
 BEGIN TRAN;
 INSERT dbo.product(product_code,product_name,category_id,price,status,description)
 SELECT v.code,v.name,(SELECT MIN(category_id) FROM dbo.category),10,N'在售',N'仅随机实验副本使用'
 FROM (VALUES('W13-P6',N'并发实验六克杯'),('W13-P2',N'并发实验两克杯'))v(code,name)
 WHERE NOT EXISTS(SELECT 1 FROM dbo.product p WHERE p.product_code=v.code);
 DELETE r FROM dbo.recipe r JOIN dbo.product p ON p.product_id=r.product_id WHERE p.product_code IN('W13-P6','W13-P2');
 INSERT dbo.recipe(product_id,material_id,quantity)
 SELECT product_id,2,CASE product_code WHEN 'W13-P6' THEN 6 ELSE 2 END
 FROM dbo.product WHERE product_code IN('W13-P6','W13-P2');
 INSERT dbo.orders(order_no,pickup_no,member_id,source,amount,original_amount,discount_rate,discount_amount,payment_method,status,order_time)
 SELECT no,pickup,NULL,N'到店',10,10,1,0,N'微信',N'排队中',GETDATE()
 FROM (VALUES('W13-BIZ-A','W13A'),('W13-BIZ-B','W13B'),('W13-WAIT','W13W'))v(no,pickup);
 INSERT dbo.order_item(order_id,product_id,quantity,unit_price,customization)
 SELECT o.order_id,p.product_id,1,10,NULL FROM dbo.orders o JOIN dbo.product p
 ON p.product_code=CASE WHEN o.order_no='W13-WAIT' THEN 'W13-P2' ELSE 'W13-P6' END
 WHERE o.order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT');
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT o.order_no,r.material_id,r.quantity AS required_quantity,o.status FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id=o.order_id JOIN dbo.recipe r ON r.product_id=i.product_id
WHERE o.order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT');
GO
