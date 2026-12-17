# GGAT Ads Rule

GGAT 去广告模块的**个人广告补充清单**，hosts 格式。

- 这是**扩展源**，不是基础源：基础源（AWAvenue）负责大面覆盖，这里负责补它没覆盖到的广告域名
- 清单由手机端的 **GGAT 采集器**（`tools/ggat-collector.sh`）被动抓包发现并自动上传

## 订阅地址

```
https://raw.githubusercontent.com/12345678mk/GGAT-Ads-Rule/main/Filters/GGAT-Ads-Rule-hosts.txt
https://cdn.jsdelivr.net/gh/12345678mk/GGAT-Ads-Rule@main/Filters/GGAT-Ads-Rule-hosts.txt
```

在 GGAT 模块面板的「源」页里已内置该源（默认关闭，勾选启用即可）。

## 采集器用法

```sh
# 1) 抓 60 秒 DNS，挑出「基础源没拦、但设备真的访问过」的域名
sh ggat-collector.sh watch 60

# 2) 看看候选，手动挑几个加进队列
cat /data/adb/modules/GGAT_10007/.collector/candidates.txt
sh ggat-collector.sh add ad.example.com

# 3) 推送（token 放 /data/adb/modules/GGAT_10007/.gh_token 或环境变量 GH_TOKEN）
sh ggat-collector.sh publish
```

其它命令：`add-all`（候选全加）、`pending`（看队列）、`rm`（移出队列）、`sync`（拉取仓库最新）、`status`（总览）、`list`（看清单）。

## 说明

- 文件格式：`0.0.0.0 域名`，`!` 开头是注释（与 AWAvenue 等源格式兼容，可直接被 hosts/AdGuardHome/dnsmasq 消费）
- 本清单只放**广告/追踪类**域名，不放功能域名
- 模块侧的白名单优先级最高：即使清单里有域名，只要进了模块的放行白名单就不会被拦

## License

规则内容来自公开网络与个人抓取，仅供个人使用。
