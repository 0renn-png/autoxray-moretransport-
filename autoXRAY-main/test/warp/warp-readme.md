# Ставим Cloudflare WARP-cli
```
echo -e "1\n1\n40000" | bash <(curl -fsSL https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh) w
```

Удаляем WARP-cli
```
echo -e "y" | bash <(curl -fsSL https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh) u

```


Находим в `/usr/local/etc/xray/config.json` объединённое правило блокировки (`outboundTag: "block"`):
```json
      {
        "domain": [
          "domain:ifconfig.me",
          "domain:checkip.amazonaws.com",
          "domain:ipify.org",
          "domain:2ip.io",
          "geosite:category-ip-geo-detect",
          "domain:vk.com",
          "domain:vk.company",
          "domain:mradx.net",
          "domain:userapi.com",
          "domain:vk-cdn.net",
          "domain:vkuservideo.net",
          "domain:vkuservideo.com",
          "domain:ru",
          "domain:su",
          "domain:xn--p1ai",
          "geosite:yandex",
          "geosite:vk",
          "geosite:category-ru"
        ],
        "outboundTag": "block"
      }
```

> **Важно:** НЕ меняйте `"outboundTag": "block"` на `"warp"` у всего объединённого правила — иначе весь российский трафик (`domain:ru`, `geosite:yandex`, `geosite:vk`, `geosite:category-ru`) пойдёт через WARP!

Вместо этого **вынесите** нужные домены (например, сервисы проверки IP или AI) в **отдельное правило выше** правила с `"block"`:
```json
      {
        "domain": [
          "domain:ifconfig.me",
          "domain:checkip.amazonaws.com",
          "domain:ipify.org",
          "domain:2ip.io",
          "geosite:category-ip-geo-detect",
          "geosite:openai",
          "geosite:anthropic",
          "geosite:google-gemini"
        ],
        "outboundTag": "warp"
      },
      {
        "domain": [
          "domain:vk.com",
          "domain:vk.company",
          "domain:mradx.net",
          "domain:userapi.com",
          "domain:vk-cdn.net",
          "domain:vkuservideo.net",
          "domain:vkuservideo.com",
          "domain:ru",
          "domain:su",
          "domain:xn--p1ai",
          "geosite:yandex",
          "geosite:vk",
          "geosite:category-ru"
        ],
        "outboundTag": "block"
      }
```

*(В AutoXray v2 серверные домены проверки IP больше не блокируются по умолчанию, а WARP подключается через меню `autoxray` → аддоны.)*

После ручных изменений проверьте конфиг и перезапустите ядро:
```bash
jq empty /usr/local/etc/xray/config.json && xray run -test -c /usr/local/etc/xray/config.json && systemctl restart xray
```

## Если WARP по скрипту не ставится

Вы вытащили сектор «приз», и скрипту, скорее всего, не хватает виртуализации или инструкций процессора.



**Удалите скрипт**
```
echo -e "y" | bash <(curl -fsSL https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh) u
```


**Установите WARP-cf**
```
bash -c "$(curl -L https://raw.githubusercontent.com/xVRVx/autoXRAY/refs/heads/main/test/warp/warp-cf.sh)"
```


**Как удалить**
```
warp-cli disconnect; apt-get remove cloudflare-warp -y
```

[Как пустить warp через ipV6](https://github.com/xVRVx/autoXRAY/issues/195) - иногда нужно для Gemini
