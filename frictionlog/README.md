# FrictionLog

Aplicação Android para investigação académica sobre trabalho de plataformas digitais (Uber Eats, Glovo, Bolt Food, etc.).

O investigador acompanha presencialmente um estafeta durante um turno e regista o ciclo de vida dos pedidos através de uma máquina de estados simples.

---

## Pré-requisitos

| Ferramenta | Versão mínima |
|---|---|
| Flutter | 3.22 (stable) |
| Dart | 3.3 |
| Android SDK | API 24 (Android 7.0) |
| Java / JDK | 17 |

Verifica a tua instalação:

```bash
flutter doctor -v
```

---

## Instalar e executar

```bash
# 1. Navegar para a pasta do projeto
cd frictionlog

# 2. Instalar dependências
flutter pub get

# 3. Ligar um dispositivo Android (USB debugging activo)
flutter devices

# 4. Executar em modo debug
flutter run

# 5. Gerar APK de release (sem obfuscation)
flutter build apk --release
# APK gerado em: build/app/outputs/flutter-apk/app-release.apk
```

---

## Arquitetura

```
frictionlog/
├── lib/
│   ├── main.dart                       # Entry point; recupera turno aberto
│   ├── models/                         # Data classes puras (Turno, Pedido, Evento, …)
│   ├── db/
│   │   └── database_helper.dart        # SQLite: criação de tabelas + CRUD
│   ├── state_machine/
│   │   └── order_state_machine.dart    # Máquina de estados isolada; zero dependências Flutter
│   ├── services/
│   │   ├── gps_service.dart            # GPS contínuo em background via foreground service
│   │   └── export_service.dart         # Gera events.csv, gps.csv, orders.xlsx, route.gpx,
│   │                                   # route.geojson, metadata.json e pasta photos/
│   └── screens/
│       ├── shift_start_screen.dart     # Preenchimento inicial antes do turno
│       ├── main_screen.dart            # Ecrã principal (único ecrã activo durante turno)
│       └── summary_screen.dart         # Resumo e exportação pós-turno
└── android/
    └── app/src/main/AndroidManifest.xml  # Permissões GPS background + câmara + foreground service
```

---

## Máquina de estados

```
À espera
  → Pedido Atribuído
    → Chegada à Recolha
      → Pedido Recolhido
        → Chegada à Entrega
          → Entrega Concluída
            → Reposicionamento
              → Chegada ao Ponto de Espera  (termina pedido → volta a "À espera")
              → Novo Pedido Atribuído        (termina pedido → inicia novo pedido)
              → Terminar Turno               (encerra GPS, apresenta resumo)
```

O utilizador **nunca pode saltar estados**. Após cada transição existe um botão de **"Corrigir último estado"** disponível durante **20 segundos**.

---

## Base de dados (SQLite)

| Tabela | Conteúdo |
|---|---|
| `turnos` | Turnos de observação |
| `pedidos` | Pedidos dentro de cada turno |
| `eventos` | Cada mudança de estado com GPS e timestamp |
| `gps_tracks` | Track GPS contínuo (1 ponto por ≥10 m) |
| `notas` | Notas de texto associadas a turno/pedido/estado |
| `fotografias` | Caminho e metadados das fotos tiradas |

---

## Ficheiros exportados

Após terminar o turno (ou ao clicar **📤 Exportar**) são gerados:

| Ficheiro | Formato | Conteúdo |
|---|---|---|
| `events.csv` | CSV | Todos os eventos de mudança de estado |
| `gps.csv` | CSV | Track GPS completo |
| `orders.xlsx` | Excel | Resumo de pedidos + eventos + notas |
| `route.gpx` | GPX 1.1 | Percurso para SIG / GPS tools |
| `route.geojson` | GeoJSON | Percurso como LineString |
| `metadata.json` | JSON | Estatísticas do turno |
| `photos/` | pasta | Cópias das fotografias |

Os ficheiros são guardados em `/sdcard/Android/data/com.frictionlog.app/files/` e partilhados via `Share`.

---

## Permissões Android

| Permissão | Motivo |
|---|---|
| `ACCESS_FINE_LOCATION` | GPS de alta precisão |
| `ACCESS_BACKGROUND_LOCATION` | GPS com ecrã desligado |
| `FOREGROUND_SERVICE_LOCATION` | Serviço em foreground para manter GPS |
| `CAMERA` | Fotografias associadas ao estado |
| `WRITE_EXTERNAL_STORAGE` | Exportação de ficheiros (API ≤ 29) |
| `WAKE_LOCK` | CPU activa durante gravação |

---

## Verificações pré-submissão

- [x] GPS inicia automaticamente ao começar turno
- [x] GPS continua com ecrã desligado (foreground service)
- [x] Máquina de estados não permite saltos
- [x] Undo de 20 segundos apaga o último evento da BD
- [x] Recuperação após fecho inesperado (getOpenTurno no main)
- [x] Exportação CSV, XLSX, GPX, GeoJSON, JSON
- [x] Funcionamento offline (tudo local, zero rede)
- [x] SQLite com foreign keys activadas

---

## Dependências principais

| Pacote | Versão | Uso |
|---|---|---|
| `sqflite` | ^2.3.3 | SQLite |
| `geolocator` | ^12.0.0 | GPS |
| `flutter_foreground_task` | ^8.0.1 | Background service |
| `image_picker` | ^1.1.2 | Câmara |
| `csv` | ^6.0.0 | Exportação CSV |
| `excel` | ^4.0.6 | Exportação XLSX |
| `share_plus` | ^9.0.0 | Partilha de ficheiros |
| `battery_plus` | ^6.0.2 | Nível de bateria |
| `path_provider` | ^2.1.3 | Directórios do sistema |
| `intl` | ^0.19.0 | Formatação de datas |
