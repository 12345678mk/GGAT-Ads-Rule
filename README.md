# GGAT Ads Rule

GGAT 去广告模块的**个人广告补充清单**（hosts 格式）。

## 现在的主路径：模块内置采集器（不依赖 GitHub）

面板新增「采集」页（浏览器打开 `http://127.0.0.1:8080/cgi-bin/app`）：

1. **采集**：`tcpdump` 被动抓 53 端口 DNS → 自动排除「基础源已拦」和「白名单放行」→ 得到候选
2. **挑选**：面板里勾选 → 加入队列
3. **应用到模块**：写进模块规则段 `#源(local)` → 立刻热挂生效（无需重启）
4. **导出 hosts**：一键复制

命令行等价物：`/data/adb/modules/GGAT_10007/tools/collector/ggat-collector.sh`
（`watch` / `watch-bg` / `stop` / `add` / `add-all` / `rm` / `pending` / `apply` / `clear` / `export` / `list` / `publish` / `sync` / `status`）

## 仓库的作用（可选）

本仓库是这个清单的**远端备份/订阅副本**，模块「源」页里已内置 `GGAT-Ads-Rule（我的订阅）`（默认关闭）。
需要时用采集器 `publish` 推上去，或手动改这个文件。

订阅地址：

```
https://raw.githubusercontent.com/12345678mk/GGAT-Ads-Rule/main/Filters/GGAT-Ads-Rule-hosts.txt
https://cdn.jsdelivr.net/gh/12345678mk/GGAT-Ads-Rule@main/Filters/GGAT-Ads-Rule-hosts.txt
```

## 采集原理

`tcpdump -i any 'port 53'` 被动抓包，不改 DNS、不改网络配置；提取域名 → 排除基础源已拦的 → 排除白名单放行的 → 剩下的就是「基础源没覆盖、但设备真的访问过」的候选。

## License

内容来自公开网络与个人抓取，仅供个人使用。
