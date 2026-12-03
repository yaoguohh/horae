import Foundation

/// 固定的“现在”：2026-12-03 14:00（本地时区）。测试里的时刻都相对它给出，不依赖真实时钟。
let fixedNow = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 14))!
