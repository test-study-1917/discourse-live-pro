# 自建字幕模型镜像

默认情况下，实时字幕功能会在首次使用时从 Discourse 的 HuggingFace 仓库（[Discourse/Discourse-STT](https://huggingface.co/Discourse/Discourse-STT)）下载语音转文本模型。插件已将该仓库锁定到特定 commit。

部分站点无法让用户的浏览器访问 `huggingface.co`，或不希望依赖外部托管（例如内网隔离部署、企业内网环境，或希望完全掌控静态资源字节的站点）。这些站点可以自行托管模型文件，并将 `live_pro_stt_model_base_url` 站点设置指向自己的镜像地址。

镜像仅涉及**模型权重文件**。运行时资源包（Worker、Cohere 分词器、VAD、onnxruntime）始终由插件自身的 `public/` 目录直接提供服务，无需额外托管。

## 需要镜像的内容

模型仓库中每个模型对应一个目录。由于每位用户可在语音设置中自行选择模型，因此请镜像全部目录。**请原封不动保留目录名称和文件名。**

| 目录 | 模型 | 体积 |
| --- | --- | --- |
| `cohere-transcribe-2-nano-q4/` | Cohere Transcribe 2 Nano（默认，支持中文） | ~280 MB |
| `cohere-transcribe-2-q4/` | Cohere Transcribe 2（支持中文） | ~1.3 GB |
| `ultra-q4/` | Parakeet Ultra，4-bit 编码器 | ~410 MB |
| `redux-w2a8/` | Parakeet Redux，2-bit 编码器 | ~210 MB |

两个 Parakeet 目录各包含以下三个文件：

| 文件 | 用途 |
| --- | --- |
| `encoder-model.onnx` | 量化编码器，单文件（运行于 WebGPU） |
| `decoder_joint-model.int8.onnx` | int8 解码器/联合网络（运行于 WASM） |
| `vocab.txt` | 分词器词表 |

两个 Cohere 目录各需六个文件：`encoder-fp16.onnx`、`encoder-fp16.onnx.data`、`encoder.onnx`、`encoder.onnx.data`、`decoder.bin`、`decoder.json`。浏览器依据 WebGPU 能力选择编码器。

使用插件锁定的 commit 下载这些文件（锁定版本见 `assets/javascripts/discourse/lib/live-pro/stt-models.js` 中的 `DEFAULT_MODEL_ROOT`）：

```bash
REV=adea09a3f301fb6f057b3911541789a700d3a25f
BASE="https://huggingface.co/Discourse/Discourse-STT/resolve/$REV"
PARAKEET_FILES="encoder-model.onnx decoder_joint-model.int8.onnx vocab.txt"
COHERE_FILES="encoder-fp16.onnx encoder-fp16.onnx.data encoder.onnx encoder.onnx.data decoder.bin decoder.json"

download() {
  mkdir -p "discourse-stt/$1"
  for f in $2; do
    curl -fL -o "discourse-stt/$1/$f" "$BASE/$1/$f"
  done
}

download cohere-transcribe-2-nano-q4 "$COHERE_FILES"
download cohere-transcribe-2-q4 "$COHERE_FILES"
download ultra-q4 "$PARAKEET_FILES"
download redux-w2a8 "$PARAKEET_FILES"
```

Cohere 模型采用 Apache-2.0 协议，Parakeet 模型采用 CC-BY-4.0 协议。仓库的 README 中列出了各个文件的署名信息与原始来源。

插件仅请求 `<base_url>/<folder>/<file>`，不会请求其他路径。

## 托管要求

这些文件由运行在论坛同源 Web Worker 中的**浏览器**直接拉取，而非由 Discourse 服务端拉取。因此镜像地址必须能被你的用户访问，且若部署在不同源（origin）下，必须正确配置 CORS：

- 每个文件均需返回 `Access-Control-Allow-Origin: <forum origin>`（或 `*`）。
- 如果论坛通过 HTTPS 提供服务，镜像也必须使用 HTTPS（混合内容会被浏览器拦截）。
- 返回正确的 `Content-Length`（任何标准静态文件服务器默认都会发送），字幕浮层依赖它来显示下载进度。无需支持 Range 分片请求。
- 建议配置长期缓存响应头，因为同一版本的模型文件永不改变。

nginx 配置示例：

```nginx
location /models/discourse-stt/ {
  root /var/www;
  add_header Access-Control-Allow-Origin "https://forum.example.com";
  add_header Cache-Control "public, max-age=31536000, immutable";
}
```

随后配置站点设置（末尾斜杠可有可无）：

```
live_pro_stt_model_base_url = https://cdn.example.com/models/discourse-stt
```

## 更新镜像

浏览器会持久化缓存其使用过的模型副本，并按 URL 进行索引。如果你在同一个 URL 下直接覆盖替换了文件，已经缓存过旧副本的用户将继续使用旧版本。

当插件升级到新的模型修订版本时，请将新文件发布到新的目录路径下并更新站点设置。例如，将修订哈希放到路径中：`.../discourse-stt/<rev>/`。

每个浏览器仅会保留一份模型副本。切换模型或更改镜像 URL 时，系统会自动释放此前的旧副本。

## 验证镜像

端到端冒烟测试工具位于 `discourse_voice_assets` gem 仓库中，与发布的 Worker 资源包放在一起。它可以针对任意一个本地模型目录运行测试：

```bash
flite -t "the quick brown fox jumps over the lazy dog" /tmp/fix.wav
STT_MODEL_DIR=/path/to/discourse-stt/ultra-q4 \
  node scripts/smoke-stt-worker.mjs /tmp/fix.wav
STT_ENGINE=cohere STT_MODEL_DIR=/path/to/discourse-stt/cohere-transcribe-2-nano-q4 \
  node scripts/smoke-stt-worker.mjs /tmp/fix.wav
```

也可以直接指向镜像 URL 进行测试：

```bash
STT_MODEL_BASE_URL=https://cdn.example.com/models/discourse-stt/ultra-q4 \
  node scripts/smoke-stt-worker.mjs /tmp/fix.wav
```

该测试工具会在 Chromium 中加载随插件发布的 Worker（需要支持 WebGPU），若音频片段未能成功转录则测试失败。
