# ftbs-be

Backend hệ thống đặt vé máy bay. Yêu cầu nghiệp vụ: [`docs/PRD.md`](docs/PRD.md).

Spring Boot 4.2, Java 25, PostgreSQL 17, Redis 7, Flyway, Spring Data JPA.

## Chạy local

1. Copy `.env.example` thành `.env` (đã gitignore) và điền `DB_PASSWORD`.
2. Bật PostgreSQL và Redis:
   ```bash
   docker compose up -d
   ```
3. Chạy app (Flyway tự chạy migration khi khởi động):
   ```bash
   ./mvnw spring-boot:run      # PowerShell: .\mvnw.cmd spring-boot:run
   ```

Test dùng Testcontainers (PostgreSQL thật), cần Docker đang chạy:

```bash
./mvnw test
```

## Cấu trúc

```
com.ftbs
├── FtbsApplication
├── common
│   ├── config  # AppTime (múi giờ nghiệp vụ), ClockConfig
│   ├── error   # ErrorCode, BusinessException, GlobalExceptionHandler (ProblemDetail)
│   └── web     # ApiPaths, RequestIdFilter, WebConfig
├── airline     # Airline, FareClass, CabinClass
└── flight      # Flight, FlightFareInventory, tìm chuyến bay
```

Mỗi module nghiệp vụ là một package riêng dưới `com.ftbs` (ví dụ `com.ftbs.booking`).

## Database

Schema quản lý bằng Flyway trong `src/main/resources/db/migration`:

- `V1__init_flight_booking_schema.sql`: bảng `flights`, `bookings`, `idempotency_records`, `payment_events`
- `V2__seed_flights.sql`: chuyến bay mẫu VNA, VJ, SPA (14 ngày tới) và các chuyến ít ghế để test race condition
- `V3__airlines_fare_classes_booking_items.sql`: hãng bay, hạng vé (hành lý, điều kiện vé), gói hành lý mua thêm, chi tiết ghế trong booking
- `V4__passengers_tickets_inventory_pricing.sql`: sân bay, giờ đến, tồn kho ghế và giá theo hạng vé, hành khách, PNR, vé điện tử, cơ cấu giá (VAT, phí sân bay, phí an ninh)
- `V5__users_passenger_pricing_payments.sql`: tài khoản, hồ sơ hành khách đã lưu, giá trẻ em/em bé, thanh toán, hoàn tiền
- `V6__aircraft_seat_maps_flight_ops_check_in.sql`: cấu hình máy bay, sơ đồ ghế, phí chọn ghế, trạng thái chuyến bay, check-in, thẻ lên máy bay, thẻ hành lý
- `V7__ancillaries_promotions_booking_history.sql`: dịch vụ bổ trợ, mã khuyến mãi, lịch sử trạng thái booking

| Bảng | Nội dung |
| --- | --- |
| `airports` | Sân bay, múi giờ, phí phục vụ hành khách, phí an ninh |
| `airlines` | Hãng bay, tiền tố số vé (3 số) |
| `fare_classes` | Hạng vé của từng hãng: khoang, hành lý xách tay/ký gửi (kg, kiện), phí hoàn, đổi, no-show |
| `baggage_options` | Gói ký gửi mua thêm |
| `flights` | Chuyến bay: hãng, chặng, giờ đi/đến, nhà ga, loại máy bay |
| `flight_fare_inventory` | Giá và số ghế còn theo từng hạng vé trên từng chuyến (khoá ghế khi giữ chỗ) |
| `bookings` | Đơn đặt: PNR, liên hệ, trạng thái, hạn giữ chỗ |
| `passengers` | Hành khách: loại ADT/CHD/INF, họ tên, ngày sinh, giấy tờ; em bé đi kèm một người lớn |
| `tickets` | Vé điện tử 13 số, mỗi hành khách một vé cho mỗi hãng |
| `booking_items` | Mỗi hành khách trên mỗi chặng: hạng, ghế, hành lý, giá chi tiết, trạng thái coupon |
| `users`, `user_travelers` | Tài khoản (khách, nhân viên, admin) và hồ sơ hành khách đã lưu; booking không cần tài khoản |
| `payments`, `refunds` | Giao dịch thanh toán (không thu tiền vé 2 lần) và hoàn tiền |
| `aircraft_configurations`, `seats` | Sơ đồ ghế theo hãng + loại máy bay: khoang, cửa sổ/lối đi, hàng thoát hiểm, phí chọn ghế |
| `boarding_passes`, `baggage_tags` | Check-in, thẻ lên máy bay, thẻ hành lý ký gửi |
| `ancillary_products`, `booking_item_ancillaries` | Dịch vụ bổ trợ (suất ăn, xe lăn, dụng cụ thể thao…) theo hãng |
| `promo_codes`, `promo_redemptions` | Mã khuyến mãi, giới hạn lượt dùng |
| `booking_status_history` | Lịch sử chuyển trạng thái booking |

Một booking có nhiều chặng (khứ hồi, nối chuyến) qua `booking_items.segment_no`.

- Đổi schema: tạo file `V<n>__mo_ta.sql` mới, không sửa file đã chạy.
- Hibernate chạy ở chế độ `validate`, nên entity phải khớp với migration.
- Reset DB local: `docker compose down -v && docker compose up -d`.

## API

| Method | URL | Mô tả |
| --- | --- | --- |
| GET | `/api/v1/flights/search` | Tìm chuyến bay một chiều / khứ hồi |
| GET | `/actuator/health` | Health check (gồm DB và Redis) |

### Tìm chuyến bay

```
GET /api/v1/flights/search?origin=SGN&destination=HAN&departureDate=2027-01-01
    &tripType=ROUND_TRIP&returnDate=2027-01-05&passengers=2
```

| Param | Bắt buộc | Mô tả |
| --- | --- | --- |
| `origin`, `destination` | có | Mã IATA 3 chữ cái (không phân biệt hoa thường), phải khác nhau |
| `departureDate` | có | `yyyy-MM-dd`, theo giờ Việt Nam, không ở quá khứ |
| `tripType` | không | `ONE_WAY` (mặc định) hoặc `ROUND_TRIP` |
| `returnDate` | khi `ROUND_TRIP` | `yyyy-MM-dd`, không trước `departureDate`; chỉ dùng cho `ROUND_TRIP` |
| `passengers` | không | 1–9, mặc định 1; chỉ trả chuyến còn đủ ghế |

Trả về `outbound` (chiều đi) và `inbound` (chiều về, chặng ngược lại vào `returnDate`; `null` nếu
`ONE_WAY`), sắp theo giờ bay. Mỗi chuyến có giờ đi/đến, thời lượng, `lowestFare` và danh sách
`fares` (rẻ nhất trước): hạng vé, hạng đặt chỗ, giá cơ bản, số ghế còn, hành lý xách tay/ký gửi,
phí hoàn/đổi, `status`. Chỉ trả hạng vé còn đủ ghế cho `passengers`. Chỉ trả chuyến đang mở bán
(`SCHEDULED` hoặc `DELAYED`); chuyến đã huỷ, đang lên máy bay, đã cất cánh hoặc hết ghế
không được trả về. Giá là giá cơ bản một khách, chưa gồm VAT và phí sân bay.

## Xử lý lỗi

Mọi lỗi trả về dạng ProblemDetail (RFC 9457), thêm các trường `code`, `requestId`, `timestamp`:

```json
{
  "type": "about:blank",
  "title": "Not Found",
  "status": 404,
  "detail": "Booking not found: 42",
  "instance": "/api/v1/bookings/42",
  "code": "NOT_FOUND",
  "requestId": "3f2c9a1e-...",
  "timestamp": "2026-12-29T06:38:10Z"
}
```

| HTTP | `code` | Khi nào |
| --- | --- | --- |
| 400 | `BAD_REQUEST` | JSON sai, sai kiểu tham số, thiếu tham số |
| 400 | `VALIDATION_FAILED` | Không qua Bean Validation; chi tiết theo field trong `errors` |
| 404 | `NOT_FOUND` | Không có resource hoặc route |
| 409 | `CONFLICT` | Trùng dữ liệu, update đồng thời, sai trạng thái |
| 422 | `BUSINESS_RULE_VIOLATION` | Input hợp lệ nhưng vi phạm luật nghiệp vụ |
| 500 | `INTERNAL_ERROR` | Lỗi không lường trước; chi tiết chỉ có trong log |

Trong code: `throw BusinessException.notFound("Booking", id)`, `BusinessException.conflict(...)`,
`BusinessException.ruleViolation(...)`.

**Request id:** client có thể gửi header `X-Request-Id` (hoặc `X-Correlation-Id`). Nếu không gửi
hoặc giá trị không hợp lệ, server tự tạo UUID. Id được trả lại trong header `X-Request-Id`, nằm trong
body lỗi và trong mọi dòng log của request đó, nên tra log theo id được.
