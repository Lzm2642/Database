/* Display-name migration only. Keep option/material IDs, prices and stock intact. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 50250,N'请明确选择课程库或独立测试库。',1;
IF @@TRANCOUNT<>0 THROW 50250,N'名称更新不得有外层事务。',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @names TABLE(old_name nvarchar(20),new_name nvarchar(20));
 INSERT @names VALUES(N'黑波波',N'黑糖珍珠'),(N'芋圆波波',N'芋圆');
 IF EXISTS(SELECT 1 FROM @names n JOIN dbo.[option] old_o ON old_o.option_name=n.old_name
           JOIN dbo.spec s ON s.spec_id=old_o.spec_id AND s.spec_name=N'加料'
           JOIN dbo.[option] new_o ON new_o.spec_id=s.spec_id AND new_o.option_name=n.new_name)
    THROW 50251,N'旧名和新名同时存在，请先核对选项ID，拒绝自动合并。',1;
 UPDATE o SET option_name=n.new_name FROM dbo.[option] o
 JOIN dbo.spec s ON s.spec_id=o.spec_id AND s.spec_name=N'加料'
 JOIN @names n ON n.old_name=o.option_name;
 UPDATE dbo.material SET material_name=N'芋圆'
 WHERE material_code='M019' AND material_name=N'芋圆波波';
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
