# GGAT Ads Rule

GGAT 去广告模块的**个人广告补充清单**（hosts 格式）。

## 怎么用（推荐：独立脚本，不装进模块）

脚本：`tools/ggat-collector.sh`（也可以直接下到手机 `/sdcard/Download/ggat-collector.sh`）

```sh
C=/sdcard/Download/ggat-collector.sh

# 一键：抓 60 秒 DNS → 候选全部入队 → 自动上传到本仓库
sh $C auto 60

# 分步
sh $C watch 60            # 抓取，看候选（.collector/candidates.txt）
sh $C watch 60 taobao.com # 只看某主域
sh $C add ad.example.com  # 手动加一条
sh $C add-all             # 候选全加
sh $C pending             # 看队列
sh $C publish             # 上传（本仓库）
sh $C sync                # 拉取仓库最新
sh $C list                # 看仓库清单
sh $C status              # 总览
```

依赖：`root`、`tcpdump`、`curl`（Android 自带）。令牌放 `/data/adb/modules/GGAT_10007/.gh_token`（0600）或环境变量 `GH_TOKEN` 或 `~/.ggat_token`。

## 采集原理

`tcpdump -i any 'port 53'` 被动抓 DNS 查询（不改 DNS、不改网络配置）→ 提取域名 → 排除「模块已装规则里的」和「白名单放行的」→ 剩下的就是基础源没覆盖、但设备真的访问过的候选。

## 这个仓库的用途

- 作为**清单的远端备份**
- 作为**订阅源**：模块「源」页里已内置 `GGAT-Ads-Rule（我的订阅）`（默认关闭）
- 也可以被别的工具消费（AdAway / AdGuard Home / dnsmasq / Clash 等都能读 hosts 格式）

订阅地址：

```
https://raw.githubusercontent.com/12345678mk/GGAT-Ads-Rule/main/Filters/GGAT-Ads-Rule-hosts.txt
https://cdn.jsdelivr.net/gh/12345678mk/GGAT-Ads-Rule@main/Filters/GGAT-Ads-Rule-hosts.txt
```

## License

内容来自公开网络与个人抓取，仅供个人使用。
