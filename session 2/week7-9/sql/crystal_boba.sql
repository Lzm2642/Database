/* Teaching addon: crystal boba, 30g per cup, default surcharge 3 yuan.
   Reuse M017 stock; never create material or alter existing stock/prices. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
 THROW 50260,N'请明确选择课程库或独立测试库。',1;
IF @@TRANCOUNT<>0 THROW 50260,N'安装不得有外层事务。',1;
BEGIN TRY
 BEGIN TRANSACTION;
 IF NOT EXISTS(SELECT 1 FROM dbo.material WHERE material_code='M017' AND material_name=N'寒天晶球' AND unit=N'克')
  THROW 50261,N'需要M017寒天晶球，单位克；请先核对原料映射。',1;
 IF (SELECT COUNT(*) FROM dbo.spec WHERE spec_name=N'加料')<>1
  THROW 50261,N'需要唯一的加料规格。',1;
 DECLARE @spec int=(SELECT spec_id FROM dbo.spec WHERE spec_name=N'加料');
 IF NOT EXISTS(SELECT 1 FROM dbo.[option] WITH(UPDLOCK,HOLDLOCK) WHERE spec_id=@spec AND option_name=N'脆啵啵')
  INSERT dbo.[option](spec_id,option_name,price_adjust) VALUES(@spec,N'脆啵啵',3);
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
