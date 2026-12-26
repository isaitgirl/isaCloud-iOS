# whisper.cpp no isaCloud iOS

Transcrição local de áudio (Whisper). O motor roda no app `Monal`, nunca no `monalxmpp`, na
`NotificationService` nem na `shareSheet`.

## Estrutura

- `whisper.cpp/`: vendor do whisper.cpp (com ggml), commit `c331e9ca30b539cb5104150cabd654b6d6cd011c`
  (o mesmo fixado no Android, segundo o guia; o vendor não tem `.git`, então esse hash não é verificável aqui). Tem o patch isaCloud (marcadores `// isaCloud`), explicado abaixo.
- `build/`: saída local, ignorada pelo Git. Contém `whisper.xcframework` (device arm64 e simulador
  arm64 + x86_64), `headers/` com o module map `whisper` e os logs da compilação.
- `../scripts/build-whisper-ios.sh`: gera o xcframework.

## Gerar o xcframework

```sh
scripts/build-whisper-ios.sh            # pula se a xcframework estiver em dia
scripts/build-whisper-ios.sh --force    # recompila tudo
```

Requisitos: `cmake` no PATH (`brew install cmake` ou `port install cmake`) e Xcode com os SDKs do
iPhoneOS e do iPhoneSimulator. O alvo mínimo é iOS 17.0.

Variáveis: `WHISPER_IOS_ACCELERATE=0` desliga o Accelerate; `WHISPER_IOS_JOBS=N` define o paralelismo.

O script compila com `BUILD_SHARED_LIBS=OFF`, sem testes, exemplos, servidor, OpenMP, Metal, BLAS,
CoreML e curl. Junta `whisper`, `ggml`, `ggml-base` e `ggml-cpu` com `libtool`.

## Regra de CPU (iPhone XR, chip A12)

O XR não tem as extensões `dotprod` nem `i8mm`. Por isso a lib do device é compilada com
`-march=armv8.2-a+fp16` no máximo, com `GGML_NATIVE=OFF`. Não habilite `dotprod`, `i8mm`, `sve`
nem `bf16`. Ao final, o script roda `xcrun otool -tv` na lib do device e falha se achar `sdot`,
`udot`, `smmla`, `ummla`, `usmmla`, `sudot`, `usdot`, `bfdot` ou `bfmmla`.

## Patch isaCloud no whisper.cpp

Mesmo patch do Android, para o encoder ter heartbeat de progresso e cancelamento no meio do encode:

1. `src/whisper.cpp`: `ggml_graph_compute_helper` aceita `abort_callback` e o repassa a cada backend
   com `ggml_backend_set_abort_callback` (via `ggml_backend_reg_get_proc_address`).
2. Os chamadores de encode e decode passam o callback ao helper.

O backend CPU já chama o `abort_callback` a cada nó do grafo (`ggml/src/ggml-cpu/ggml-cpu.c`).
Ao atualizar o vendor, reaplique o patch e confira os marcadores `// isaCloud` com `grep -rn isaCloud`.

## Fora do MVP

Metal (o trabalho na GPU pode derrubar o app ao ir para segundo plano) e `GGML_OPENMP`.

## Arquivos do app que usam o motor

- `Monal/Classes/WhisperEngine.h` e `WhisperEngine.mm`: facade Objective-C++. O header não expõe C++.
- `Monal/Classes/TranscriptionDecoder.swift`: decodifica para PCM Float32 mono 16 kHz com
  `AVAudioFile` + `AVAudioConverter`, em blocos.
