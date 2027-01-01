# ADR 0017 在本机识别日语，单独翻译生成的字幕

Iroru 在本机识别日语，先将带时间轴的原文保存到字幕库。
首次使用时，Iroru 会请求确认自动翻译。
确认后，Iroru 只将字幕文字发给翻译源。
翻译失败时可以用已保存的原文重试，无需重新识别音频。

## 识别模型

Android、iOS、Windows、macOS 和 Linux 共用
[Haas-ja-v1.0 INT8](https://k2-fsa.github.io/sherpa/onnx/pretrained_models/offline-transducer/nemo/haas-ja-v1.0.html)。
首次使用时，Iroru 下载约 661 MB 的模型文件。
识别过程复用播放器的 libmpv 解码音频。
独立的解码实例不改变当前播放进度。

选用 Haas 的依据是[日语识别评测](https://huggingface.co/Parakeet-Inc/kanaria#evaluation)。
在 5 个测试集上，Haas 的加权字符错误率为 6.12%。
Parakeet 和 ReazonSpeech k2-v2 INT8 的结果分别为 7.23% 和 7.99%。
评测未覆盖[旧版](0003-local-audio-subtitle-generation.md)使用的混合精度配置。
这些结果不能代表耳语识别的准确率。

## 字幕归属

同一条音频的在线播放、缓存和下载共用生成的字幕。
不同作品、目录或章节的同名音频分别保存字幕。
译文按目标语言区分，沿用原文时间轴和已有的自动保存设置。
关闭自动保存后，译文只在本次应用运行期间可用。
