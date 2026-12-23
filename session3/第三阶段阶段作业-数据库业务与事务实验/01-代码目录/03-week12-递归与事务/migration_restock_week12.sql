/* 王鹏杰：仅迁移补货单据；分类层级迁移由黎子木负责。
   历史记录不回填、不改审批结果；新过程以记录存在性阻止历史单重复入库。 */
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
GO
BEGIN TRANSACTION;
BEGIN TRY
    IF COL_LENGTH(N'dbo.restock_request', N'received_time') IS NULL
        ALTER TABLE dbo.restock_request ADD received_time DATETIME NULL;
    IF COL_LENGTH(N'dbo.restock_record', N'batch_id') IS NULL
        ALTER TABLE dbo.restock_record ADD batch_id INT NULL
            CONSTRAINT FK_restock_record_batch REFERENCES dbo.material_batch(batch_id);
    ALTER TABLE dbo.restock_request DROP CONSTRAINT CK_restock_request_status;
    ALTER TABLE dbo.restock_request WITH CHECK ADD CONSTRAINT CK_restock_request_status
        CHECK (status IN (N'待审核', N'已通过', N'已驳回', N'已入库'));
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
