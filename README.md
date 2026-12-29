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
└── flight      # Flight entity, tìm chuyến bay
```

Mỗi module nghiệp vụ là một package riêng dưới `com.ftbs` (ví dụ `com.ftbs.booking`).

## Database

Schema quản lý bằng Flyway trong `src/main/resources/db/migration`:

- `V1__init_flight_booking_schema.sql`: bảng `flights`, `bookings`, `idempotency_records`, `payment_events`
- `V2__seed_flights.sql`: chuyến bay mẫu VNA, VJ, SPA (14 ngày tới) và các chuyến ít ghế để test race condition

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
`ONE_WAY`), sắp theo giờ bay. Chuyến đã cất cánh và chuyến hết ghế không được trả về.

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
