import Foundation
import PasslineCore
import SwiftData

@MainActor
enum SampleDataSeeder {
    /// Seeds a realistic Japan trip demonstrating all 4 time modes, multi-barcode swipe, and hotel stay pinning.
    /// Localized cleanly for EN and ZH with generic, trademark-safe issuer & venue names.
    static func createDemoTrip(in context: ModelContext) -> Trip {
        let tz = TimeZone(identifier: "Asia/Tokyo")!
        let today = WallClockDate.today(in: tz)
        let day1 = today.isoString
        let day2 = today.addingDays(1).isoString
        let day3 = today.addingDays(2).isoString
        let day4 = today.addingDays(3).isoString

        let trip = Trip(
            name: String(localized: "Kansai Rail & Onsen Trip"),
            destinationName: String(localized: "Osaka · Kyoto"),
            timeZoneIdentifier: "Asia/Tokyo",
            startDateString: day1,
            endDateString: day4,
            accentHex: TripAccent.amber.rawValue
        )
        context.insert(trip)

        let hotelAddress = String(localized: "18 Shijo-dori, Shimogyo-ku, Kyoto")

        // 1. Multi-day Hotel Stay (no QR, uses large confirmation code + access PIN, pinned across stay days)
        let hotel = Voucher(
            trip: trip,
            category: .hotel,
            title: String(localized: "Shijo Machiya Onsen Inn"),
            subtitle: String(localized: "Breakfast Included · Private Bath Suite"),
            providerName: String(localized: "Direct Booking"),
            timeMode: .multiDaySpan,
            startDateString: day1,
            startTimeString: "15:00",
            endDateString: day3,
            endTimeString: "11:00",
            confirmationCode: "HTL-4892-7710",
            accessPin: "6842#",
            seatOrRoomInfo: String(localized: "Room 302 · Camellia"),
            locationName: String(localized: "4 min walk from Shijo Station"),
            address: hotelAddress,
            notes: String(localized: "Self check-in after 22:00. Enter 6842# on the lobby keypad to collect your room key.")
        )
        context.insert(hotel)
        let hotelText = VoucherAttachment(
            voucher: hotel,
            kind: .rawText,
            originalFilename: "Hotel_Confirmation.txt",
            rawText: "Hotel Confirmation #HTL-4892-7710\nCheck-in: \(day1) 15:00\nCheck-out: \(day3) 11:00\nDoor PIN: 6842#\nAddress: \(hotelAddress)"
        )
        context.insert(hotelText)

        // 2. Exact-time Train Ticket with 2 QR codes (2 adults)
        let train = Voucher(
            trip: trip,
            category: .transport,
            title: String(localized: "Airport Express 24"),
            subtitle: String(localized: "Kansai Airport → Kyoto · 2 Adults"),
            providerName: String(localized: "Rail Express"),
            timeMode: .exact,
            startDateString: day1,
            startTimeString: "13:16",
            endDateString: day1,
            endTimeString: "14:36",
            confirmationCode: "EXP-903421",
            seatOrRoomInfo: String(localized: "Car 4 · Seats 7A / 7B"),
            locationName: String(localized: "Kansai Airport Station, Platform 4"),
            address: String(localized: "Kansai Airport Station, Osaka, Japan"),
            notes: String(localized: "Scan the QR code directly at the dedicated gate—no paper ticket pickup needed.")
        )
        context.insert(train)
        context.insert(VoucherBarcode(voucher: train, sortOrder: 0, label: String(localized: "Adult 1 · 7A"), payload: "EXPRESS24-CAR4-7A-903421", symbology: .qr))
        context.insert(VoucherBarcode(voucher: train, sortOrder: 1, label: String(localized: "Adult 2 · 7B"), payload: "EXPRESS24-CAR4-7B-903421", symbology: .qr))

        // 3. Exact-time Onsen Reservation (entry QR + dinner voucher QR)
        let onsen = Voucher(
            trip: trip,
            category: .onsen,
            title: String(localized: "Arashiyama Private Open-Air Onsen"),
            subtitle: String(localized: "60-min Private Bath + Kaiseki Dinner"),
            providerName: String(localized: "Onsen Direct"),
            timeMode: .exact,
            startDateString: day2,
            startTimeString: "17:30",
            endDateString: day2,
            endTimeString: "19:30",
            confirmationCode: "ONS-7731092",
            locationName: String(localized: "South of Togetsukyo Bridge, Kyoto"),
            address: String(localized: "1 Arashiyama Kamikawaracho, Kyoto"),
            notes: String(localized: "Arrive 15 minutes early to scan your entry QR; show the second QR code for dinner.")
        )
        context.insert(onsen)
        context.insert(VoucherBarcode(voucher: onsen, sortOrder: 0, label: String(localized: "Private Onsen Entry"), payload: "ONSEN-ENTRY-7731092", symbology: .qr))
        context.insert(VoucherBarcode(voucher: onsen, sortOrder: 1, label: String(localized: "Kaiseki Dinner Voucher"), payload: "ONSEN-DINNER-7731092", symbology: .qr))

        // 4. Single-day all-day Attraction Ticket
        let museum = Voucher(
            trip: trip,
            category: .ticket,
            title: String(localized: "Kyoto Digital Art Museum"),
            subtitle: String(localized: "All-Day Flexible Entry Ticket"),
            providerName: String(localized: "Museum Official"),
            timeMode: .singleDay,
            startDateString: day2,
            confirmationCode: "DAM-KYOTO-5519",
            locationName: String(localized: "Minami-ku Exhibition Hall, Kyoto"),
            address: String(localized: "Minami-ku, Kyoto, Japan"),
            notes: String(localized: "Direct QR scan at the entrance gate—no ticket exchange required.")
        )
        context.insert(museum)
        context.insert(VoucherBarcode(voucher: museum, sortOrder: 0, label: String(localized: "Entry QR Code"), payload: "MUSEUM-KYOTO-5519-ADULT", symbology: .qr))

        // 5. Flexible Pass (top "Anytime · Passes")
        let pass = Voucher(
            trip: trip,
            category: .transport,
            title: String(localized: "Kansai 3-Day City Rail Pass"),
            subtitle: String(localized: "Valid Any 3 Days · Metro & Private Rail"),
            providerName: String(localized: "City Transit"),
            timeMode: .flexiblePass,
            startDateString: day1,
            endDateString: day4,
            confirmationCode: "CRP-3DAY-8812",
            notes: String(localized: "Increase screen brightness when scanning the QR code at ticket gates.")
        )
        context.insert(pass)
        context.insert(VoucherBarcode(voucher: pass, sortOrder: 0, label: String(localized: "Transit Pass QR"), payload: "CITY-PASS-3D-8812-ACTIVE", symbology: .qr))

        try? context.save()
        return trip
    }
}
