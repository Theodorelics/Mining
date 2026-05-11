# Equium ($EQM) — анализ майнинга и скрипт запуска

Стартовый набор для майнинга **Equium** — CPU-майнируемого токена на Solana ([equium.xyz/mine](https://www.equium.xyz/mine)). Скрипт `start_mining.sh` ставит зависимости, собирает официальный CLI-майнер и запускает его на вашем кошельке.

---

## 1. Как устроен майнинг Equium

| Параметр | Значение |
|---|---|
| Сеть | Solana (mainnet) |
| Program ID | `ZKGMUfxiRCXFPnqz9zgqAnuqJy15jk7fKbR4o6FuEQM` |
| PoW-алгоритм | **Equihash (96, 5)** — memory-bound, ~50 МБ RAM на поток |
| Время блока | ~60 секунд |
| Награда | 25 EQM/блок, халвинг каждые ~8.6 мес. |
| Hard cap | 21 000 000 EQM |
| Пересчёт сложности | каждые 60 блоков |
| Привязка решения | к публичному ключу майнера (анти-front-running) |
| Комиссия за блок | < 0.001 SOL |

### Поток майнинга

1. Майнер запрашивает у Solana RPC текущее состояние программы Equium: `challenge` (32-байтный хэш текущего раунда) и `target` (граница сложности).
2. Worker-потоки независимо перебирают `nonce`-ы. Каждая попытка — `Equihash(96,5)(challenge ‖ miner_pubkey ‖ nonce)`. Привязка к `miner_pubkey` означает, что готовое решение нельзя «украсть» и отправить с чужого кошелька.
3. Поток, нашедший решение с хэшем ниже `target`, сигнализирует остальным и формирует Solana-транзакцию `mine(nonce, solution)` к program ID.
4. On-chain программа верифицирует Equihash-решение, проверяет, что оно соответствует текущему `challenge` и `target`, и переводит 25 EQM на `miner_pubkey`.
5. Сложность авто-подстраивается каждые 60 блоков, чтобы держать ~1-минутные блоки.

GPU-фермы не дают значительного преимущества: Equihash 96,5 упирается в память, а не в чистый compute.

### Что нужно

- **CPU** с несколькими ядрами (любой современный x86_64 / aarch64).
- **RAM**: ~50 МБ × число потоков (например, 8 ядер ≈ 400 МБ).
- **Solana keypair** (`~/.config/solana/id.json`) с небольшим балансом SOL (< 0.01) на комиссии.
- **RPC endpoint** — публичный `api.mainnet-beta.solana.com` рейт-лимитит под нагрузкой. Рекомендуется бесплатный ключ Helius / QuickNode / Triton.

---

## 2. Быстрый старт

```bash
git clone <this-repo>
cd Mining

# (опционально) сконфигурировать
cp .env.example .env
$EDITOR .env

# запустить — поставит Rust, Solana CLI, склонирует upstream, соберёт, начнёт майнить
./start_mining.sh
```

При первом запуске:

- если нет `cargo` — установится `rustup`;
- если нет `solana-keygen` — установится Solana CLI;
- если нет keypair-а по `KEYPAIR` — предложит сгенерировать;
- склонирует [`HannaPrints/equium`](https://github.com/HannaPrints/equium) и соберёт `equium-miner` в release-режиме (несколько минут).

Затем выводится pubkey кошелька — **переведите туда ~0.01 SOL** на комиссии, иначе транзакции с решениями не пройдут.

### Переменные окружения / `.env`

| Переменная | Назначение | Дефолт |
|---|---|---|
| `RPC_URL` | Solana RPC endpoint | `https://api.mainnet-beta.solana.com` |
| `KEYPAIR` | путь к JSON keypair-у | `$HOME/.config/solana/id.json` |
| `THREADS` | число solver-потоков (0 = все физические ядра) | `0` |
| `MAX_BLOCKS` | остановиться после N блоков (0 = бесконечно) | `0` |
| `CU_LIMIT` | compute-unit limit на `mine`-транзакцию | `1400000` |
| `MAX_NONCES_PER_ROUND` | потолок попыток nonce перед перезапросом state | `4096` |
| `EQUIUM_DIR` | куда клонировать upstream | `./equium` |
| `REBUILD=1` | пересобрать `equium-miner`, даже если он уже есть | — |

Любые дополнительные аргументы пробрасываются в `equium-miner`:

```bash
./start_mining.sh --program-id <ALT_PROGRAM_ID>
THREADS=4 MAX_BLOCKS=10 ./start_mining.sh
```

---

## 3. Что именно делает скрипт

`start_mining.sh` оборачивает официальный `equium-cli-miner` следующими шагами:

1. `ensure_build_deps` — на Linux/apt ставит `build-essential pkg-config libssl-dev libudev-dev`.
2. `ensure_rust` — ставит `rustup`, если нет `cargo`.
3. `ensure_solana` — ставит Solana CLI, если нет `solana-keygen`.
4. `ensure_keypair` — проверяет/создаёт keypair, печатает pubkey и напоминает закинуть SOL на комиссии.
5. `clone_or_update` — `git clone --depth=1` либо `fetch + reset --hard` upstream-репозитория.
6. `build_miner` — `cargo build -p equium-cli-miner --release` (кэширует, см. `REBUILD=1`).
7. `run_miner` — запускает `target/release/equium-miner` с параметрами из env / CLI:

   ```
   equium-miner \
     --rpc-url $RPC_URL \
     --keypair $KEYPAIR \
     --threads $THREADS \
     --max-blocks $MAX_BLOCKS \
     --cu-limit $CU_LIMIT \
     --max-nonces-per-round $MAX_NONCES_PER_ROUND
   ```

В выводе майнер показывает: номер раунда, target-хэш, время попытки в мс, хэшрейт H/s, и подпись транзакции при успехе.

---

## 4. Полезные мелочи

- **Свой собственный майнер с нуля** придётся писать на Rust против `equihash-core` из upstream-репо (`crates/equihash-core`) и Anchor-клиента `anchor-client = 0.31.1` для отправки `mine`-инструкции к program ID `ZKGMUfxiRCXFPnqz9zgqAnuqJy15jk7fKbR4o6FuEQM`. В этом репозитории сделана **обёртка над эталонной реализацией** — это быстрее, безопаснее и совместимо с любыми будущими апгрейдами протокола.
- **Публичный RPC** хорош для пробного запуска, но при долгом майнинге `429 Too Many Requests` от него съест эффективность — поднимите Helius/QuickNode/Triton ключ.
- **Не передавайте дальше** свой `id.json` — это приватный ключ кошелька, который получает награды.
- **Окупаемость** оценивайте по текущим рыночным ценам EQM, своему хэшрейту и стоимости электричества; майнинг ничего не гарантирует.

---

## Источники

- Mining page — https://www.equium.xyz/mine
- Upstream miner & on-chain программа — https://github.com/HannaPrints/equium
