# GGAT Ads Rule

GGAT 去广告模块的**个人广告补充清单**（hosts 格式）。由手机端 **GGAT 采集器**自动上传。

- 定位：**扩展源**，不是基础源。基础源（AWAvenue）负责大面覆盖，这里负责补它没覆盖到的广告域名
- 格式与 AWAvenue 等主流源兼容：`0.0.0.0 域名`，`!` 开头为注释，可直接被 hosts / AdGuardHome / dnsmasq / Clash 消费

## 订阅地址

```
https://raw.githubusercontent.com/12345678mk/GGAT-Ads-Rule/main/Filters/GGAT-Ads-Rule-hosts.txt
https://cdn.jsdelivr.net/gh/12345678mk/GGAT-Ads-Rule@main/Filters/GGAT-Ads-Rule-hosts.txt
```

在 GGAT 模块面板的「源」页已内置该源（`GGAT-Ads-Rule（我的订阅）`），勾选启用即可；
面板走 jsdelivr 镜像，发布后有分钟级 CDN 缓存延迟。

## 采集器（手机端，root）

设备路径：`/data/adb/modules/GGAT_10007/tools/collector/ggat-collector.sh`

```sh
C=/data/adb/modules/GGAT_10007/tools/collector/ggat-collector.sh

sh $C watch 60                 # 抓 60 秒 DNS，挑出「基础源没拦、但设备真访问过」的域名
sh $C watch 60 taobao.com      # 只看某个主域下的域名
sh $C add ad.example.com       # 加入待发布队列
sh $C add-all                  # 候选全加
sh $C rm ad.example.com        # 从队列和仓库移除（带墓碑，不会被 sync 带回来）
sh $C pending                  # 看队列
sh $C list                     # 看仓库清单
sh $C publish                  # 推送到本仓库
sh $C sync                     # 从仓库拉取最新
sh $C status                   # 总览
```

工作目录：`/data/adb/modules/GGAT_10007/.collector/`
- `candidates.txt` —— 本轮抓到的「基础源未覆盖」候选
- `cand_cnt.txt` —— 候选 + 出现次数（按次数排序）
- `pending.txt` —— 待发布队列
- `removed.txt` —— 已删除域名墓碑
- `repo_domains.txt` —— 仓库本地缓存

GitHub token：放在 `/data/adb/modules/GGAT_10007/.gh_token`（权限 0600，仅 root 可读），或用环境变量 `GH_TOKEN`。
只读仓库可用公开订阅地址；推送需要 token。

## 工作原理

1. `tcpdump -i any 'port 53'` 被动抓 DNS 查询（不改动任何网络配置，不需要改 DNS）
2. 提取域名 → 排除 `.arpa` 反查、排除已在 `Host/all`（基础源+各扩展源）里的、排除白名单放行的
3. 剩下的就是「基础源没拦、但设备确实访问过」的候选，由人工挑选
4. 挑选结果 `publish` 推送到本仓库；模块的「源」页订阅本文件，自动/手动合入规则

## 注意

- 模块侧白名单优先级最高：清单里的域名只要进了放行白名单就不会被拦
- 本清单只放广告/追踪类域名，不放功能域名
- `watch` 需要 root；抓包期间把目标 App 打开并操作，命中率更高

## License

内容来自公开网络与个人抓取，仅供个人使用。
