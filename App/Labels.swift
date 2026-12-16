import Foundation
import OpenCineNikon

func refusal(_ rc: PTPResponseCode) -> String {
    let labels: [UInt16:String] = [
        0x2019:"机身忙，请等待写卡或对焦完成",0x200f:"机身拒绝访问，请检查拍摄模式和远程控制权",
        0x2013:"存储卡不可用，请检查卡槽与电量",0x200a:"当前模式不支持该属性",0x201b:"机身不接受该参数格式",
        0x201c:"当前模式不接受这个值",0xa001:"机身报告硬件错误",0xa002:"未合焦，请重新对焦",
        0xa003:"无法切换控制模式",0xa004:"机身当前状态不允许操作",0xa008:"长曝光中",
        0xa00a:"请切换到允许调节光圈的模式",0xa00b:"请先启动即时取景"
    ]
    return (labels[rc.rawValue] ?? "机身未接受请求") + String(format:" · %04X",rc.rawValue)
}
func explain(_ error: Error) -> String {
    guard let e = error as? NativeCameraSessionError else {
        if let r = error as? NikonOpenCaptureRefusal {
            return "机身未启动计划，请检查照片模式、存储卡和菜单"+(r.rawResponseCode.map { String(format:" · %04X",$0) } ?? "")
        }
        return error.localizedDescription
    }
    switch e {
    case .noHost: return "请输入机身 IP"
    case .connectionFailed: return "连接失败，请核对热点、相机 IP 和本地网络权限"
    case .connectionClosed: return "相机已断开，请检查线缆、热点或机身待机状态"
    case .commandAuthorityExpired: return "当前连接已过期，请重新连接"
    case .timeout: return "机身响应超时，请唤醒相机并检查连接"
    case .unexpectedPacket, .invalidPacketLength: return "机身返回的数据不完整或格式异常"
    case .initFailed: return "无法初始化相机，请退出其他控制软件再试"
    case .operationRejected(let op,let rc): return refusal(rc)+String(format:" / %04X",op.rawValue)
    case .objectRatingRejected: return "机身不允许修改此文件的评级"
    case .localNetworkPermissionDenied: return "请在系统设置中允许 Z6Remote 访问本地网络"
    case .pairingRejected: return "配对已取消或被拒绝"
    case .pairingChallengeUnavailable: return "未取得配对码，请在相机端创建新配置。已配对时请关闭首次配对"
    case .savedProfileRequired: return "没有匹配的配置，请开启首次配对"
    case .cameraRecording: return "请先停止机身录像"
    @unknown default: return error.localizedDescription
    }
}
func focusResult(_ r: NativeCameraSession.MFDriveOutcome) -> String {
    switch r {
    case .complete: return "镜头已移动"
    case .endOfTravel: return "镜头已到行程终点"
    case .stepTooSmall: return "请增加 MF 脉冲数"
    case .refused(let rc): return refusal(rc)
    @unknown default: return "未知镜头状态"
    }
}

