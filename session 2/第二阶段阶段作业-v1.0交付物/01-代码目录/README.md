# 代码目录

> 对应任务书「代码目录」：数据库迁移脚本、数据库测试脚本、Web 应用代码、应用测试脚本。
> 完整执行日志与结果证据在 `../02-结果目录/`。

## 目录

```text
01-代码目录/
├── Web应用代码/
│   ├── app/                 页面层、业务层、数据访问层
│   ├── tests/               应用测试脚本
│   ├── tools/               一次性测试库、干净源码验证入口
│   ├── sql/                 角色、加料、批次等应用侧脚本
│   ├── run.py
│   ├── requirements.txt
│   ├── pytest.ini
│   ├── .env.example
│   └── 应用README.md
├── 数据库迁移脚本/
│   └── migration.sql        v0.1 → v1.0：表结构、数据转换、主外键与约束
├── 数据库测试脚本/
│   └── regression.sql       迁移前后关键查询、数据关系、金额、销量、库存、权限
└── 应用测试脚本/
    ├── tests/               pytest 测试文件副本（20 个）
    ├── verify_second_relay.py 一次性测试库入口副本
    ├── pytest.ini
    └── README.md
```

## 应用测试脚本

- 提交副本：`应用测试脚本/tests/`、`应用测试脚本/verify_second_relay.py`
- 运行位置：`Web应用代码/tests/`、`Web应用代码/tools/verify_second_relay.py`
- 最终结果：`../02-结果目录/03-最终回归与复现/final-r3-check/`（308 passed）
- 预览与四角色冒烟：`../02-结果目录/03-最终回归与复现/preview-check/`

## 运行与复现

完整步骤见根目录 `../README.md`。简要命令：

```cmd
cd /d "本目录\Web应用代码"
python -m pip install -r requirements.txt
copy .env.example .env
notepad .env
python run.py
```

迁移脚本与回归脚本的完整前置建库、备份、执行日志在
`../02-结果目录/02-数据库迁移与回归/`；本目录中的两个 `.sql` 是提交用代码副本。
