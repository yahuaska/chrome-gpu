// Prints which video codecs VideoToolbox can decode in hardware.
// Run: swift tools/video_codecs.swift
import VideoToolbox
let codecs: [(String, CMVideoCodecType)] = [("H.264", kCMVideoCodecType_H264), ("HEVC", kCMVideoCodecType_HEVC),
                                            ("VP9", kCMVideoCodecType_VP9), ("AV1", kCMVideoCodecType_AV1)]
for (name, c) in codecs { print("\(name): \(VTIsHardwareDecodeSupported(c) ? "hardware" : "software only")") }
