# PRD hệ thống đặt vé máy bay

Dec 22, 2026 · @Danny

## Tổng quan

Xây dựng website đặt vé máy bay bên thứ ba: khách tìm chuyến, giữ chỗ, thanh toán cho website, website trả hãng và xuất vé.

**Mục tiêu**

- Khách tự đặt và nhận vé điện tử hoàn toàn trên web.
- Không thu tiền của đơn đã hết hạn giữ chỗ.
- Mỗi đơn chỉ xuất vé một lần.

**Phạm vi bản đầu (MVP)**

- Có: tìm chuyến một chiều và khứ hồi, giữ chỗ, thanh toán online, xuất vé, trang quản trị xử lý đơn.
- Chưa có: đổi vé tự động, chọn ghế, khách sạn, điểm thưởng, đại lý con.

**Giả định:** kết nối một nhà cung cấp API, mô hình website thu tiền, đơn vị tiền tệ mặc định là VND.

## Người dùng và chức năng

Hệ thống có hai nhóm người dùng: khách đặt vé và nhân viên vận hành.

| Mã | Người dùng | Chức năng | Ưu tiên |
| --- | --- | --- | --- |
| F1 | Khách | Đăng ký, đăng nhập, hoặc đặt vé không cần tài khoản | P1 |
| F2 | Khách | Tìm chuyến theo chặng, ngày, số hành khách | P0 |
| F3 | Khách | Nhập hành khách và thông tin liên hệ | P0 |
| F4 | Khách | Giữ chỗ, xem hạn thanh toán | P0 |
| F5 | Khách | Thanh toán qua cổng online | P0 |
| F6 | Khách | Nhận vé qua email, tra cứu đơn | P0 |
| F7 | Nhân viên | Xem đơn, xử lý đơn xuất vé lỗi | P0 |
| F8 | Nhân viên | Hoàn tiền | P1 |
| F9 | Nhân viên | Cấu hình phí dịch vụ | P1 |

P0 là bắt buộc cho bản đầu, P1 làm ngay sau đó.

## Luồng đặt vé và trạng thái đơn

1. Tìm chuyến, nhận danh sách giá từ API.
2. Chọn chuyến, kiểm tra lại giá.
3. Nhập hành khách, giữ chỗ, nhận PNR và hạn thanh toán.
4. Thanh toán, xác nhận bằng webhook từ cổng thanh toán.
5. Kiểm tra số dư, trả hãng, xuất vé, gửi email.

```mermaid
stateDiagram-v2
  [*] --> CREATED
  CREATED --> HELD: giữ chỗ
  CREATED --> PAID: vé không giữ chỗ được
  HELD --> PAID: thanh toán
  HELD --> EXPIRED: quá hạn giữ
  PAID --> TICKETED: xuất vé
  PAID --> TICKET_FAILED: xuất vé lỗi
  TICKET_FAILED --> REFUNDED: hoàn tiền
```

Vé không cho giữ chỗ thì thu tiền trước rồi đặt và xuất ngay (CREATED → PAID).

## Thiết kế database

Database (PostgreSQL) gồm 8 bảng lõi và 12 bảng mở rộng, xoay quanh `bookings`. Lịch bay và giá lấy trực tiếp từ API, chỉ lưu bản chụp của chuyến khách đã chọn.

```mermaid
erDiagram
  users ||--o{ bookings : ""
  bookings ||--o{ flight_segments : ""
  bookings ||--o{ passengers : ""
  bookings ||--o{ payments : ""
  bookings ||--o{ tickets : ""
  passengers ||--o{ tickets : ""
  bookings ||--o{ booking_events : ""
```

`webhook_events` đứng riêng, dùng để chống xử lý trùng.

```sql
CREATE TABLE users (
  id            BIGSERIAL PRIMARY KEY,
  email         VARCHAR(255) NOT NULL UNIQUE,
  phone         VARCHAR(20),
  password_hash TEXT,
  role          VARCHAR(20) NOT NULL DEFAULT 'customer',
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE bookings (
  id                BIGSERIAL PRIMARY KEY,
  code              VARCHAR(12) NOT NULL UNIQUE,
  user_id           BIGINT REFERENCES users(id),
  contact_email     VARCHAR(255) NOT NULL,
  contact_phone     VARCHAR(20) NOT NULL,
  provider          VARCHAR(30) NOT NULL,
  provider_order_id VARCHAR(100),
  pnr               VARCHAR(10),
  status            VARCHAR(20) NOT NULL DEFAULT 'CREATED'
    CHECK (status IN ('CREATED','HELD','PAID','TICKETED',
                      'EXPIRED','TICKET_FAILED','REFUNDED')),
  fare_amount       NUMERIC(14,2) NOT NULL,
  service_fee       NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_amount      NUMERIC(14,2) NOT NULL,
  currency          CHAR(3) NOT NULL DEFAULT 'VND',
  hold_expires_at   TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_order_id)
);

CREATE TABLE flight_segments (
  id            BIGSERIAL PRIMARY KEY,
  booking_id    BIGINT NOT NULL REFERENCES bookings(id),
  seq           SMALLINT NOT NULL,
  airline_code  VARCHAR(3) NOT NULL,
  flight_number VARCHAR(8) NOT NULL,
  origin        CHAR(3) NOT NULL,
  destination   CHAR(3) NOT NULL,
  depart_at     TIMESTAMPTZ NOT NULL,
  arrive_at     TIMESTAMPTZ NOT NULL,
  fare_class    VARCHAR(10),
  UNIQUE (booking_id, seq)
);

CREATE TABLE passengers (
  id              BIGSERIAL PRIMARY KEY,
  booking_id      BIGINT NOT NULL REFERENCES bookings(id),
  type            VARCHAR(3) NOT NULL CHECK (type IN ('ADT','CHD','INF')),
  first_name      VARCHAR(100) NOT NULL,
  last_name       VARCHAR(100) NOT NULL,
  gender          VARCHAR(10),
  date_of_birth   DATE,
  document_number VARCHAR(30),
  document_expiry DATE,
  nationality     CHAR(2)
);

CREATE TABLE payments (
  id             BIGSERIAL PRIMARY KEY,
  booking_id     BIGINT NOT NULL REFERENCES bookings(id),
  type           VARCHAR(10) NOT NULL CHECK (type IN ('CHARGE','REFUND')),
  gateway        VARCHAR(20) NOT NULL,
  gateway_txn_id VARCHAR(100),
  amount         NUMERIC(14,2) NOT NULL,
  status         VARCHAR(10) NOT NULL
    CHECK (status IN ('PENDING','SUCCESS','FAILED')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (gateway, gateway_txn_id)
);

CREATE TABLE tickets (
  id            BIGSERIAL PRIMARY KEY,
  booking_id    BIGINT NOT NULL REFERENCES bookings(id),
  passenger_id  BIGINT NOT NULL REFERENCES passengers(id),
  ticket_number VARCHAR(20) NOT NULL UNIQUE,
  issued_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE booking_events (
  id          BIGSERIAL PRIMARY KEY,
  booking_id  BIGINT NOT NULL REFERENCES bookings(id),
  from_status VARCHAR(20),
  to_status   VARCHAR(20) NOT NULL,
  note        TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE webhook_events (
  id           BIGSERIAL PRIMARY KEY,
  source       VARCHAR(30) NOT NULL,
  event_id     VARCHAR(100) NOT NULL,
  payload      JSONB NOT NULL,
  processed_at TIMESTAMPTZ,
  UNIQUE (source, event_id)
);

CREATE INDEX idx_bookings_user ON bookings(user_id);
CREATE INDEX idx_bookings_hold ON bookings(hold_expires_at) WHERE status = 'HELD';
```

### Bảng mở rộng

Phần này chạy sau SQL lõi. Lịch sử đặt vé đã nằm ở `bookings` và `booking_events`.

| Nhóm | Bảng | Lưu gì | Ưu tiên |
| --- | --- | --- | --- |
| Tích hợp | `providers` | Nhà cung cấp API đã kết nối | P0 |
| Tích hợp | `provider_api_logs` | Lịch sử gọi API để đối soát, gỡ lỗi | P0 |
| Danh mục | `airlines`, `airports` | Hãng bay, sân bay | P0 |
| Công nợ | `supplier_transactions` | Nạp ký quỹ, trả tiền vé, hoàn về | P0 |
| Hậu mãi | `refund_requests` | Yêu cầu hoàn, đổi, hủy | P1 |
| Giá | `pricing_rules` | Phí dịch vụ theo hãng | P1 |
| Khuyến mãi | `vouchers`, `voucher_redemptions` | Mã giảm giá và lượt dùng | P1 |
| Dịch vụ thêm | `booking_ancillaries` | Hành lý, suất ăn, ghế | P1 |
| Khách hàng | `saved_passengers` | Hành khách lưu sẵn | P2 |
| Thông báo | `notifications` | Email, SMS đã gửi | P1 |

```sql
CREATE TABLE providers (
  id        BIGSERIAL PRIMARY KEY,
  code      VARCHAR(30) NOT NULL UNIQUE,
  name      VARCHAR(100) NOT NULL,
  base_url  TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true
  -- API key để trong secret manager, không lưu ở đây
);

CREATE TABLE airlines (
  code      VARCHAR(3) PRIMARY KEY,
  name      VARCHAR(100) NOT NULL,
  logo_url  TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE airports (
  code     CHAR(3) PRIMARY KEY,
  name     VARCHAR(150) NOT NULL,
  city     VARCHAR(100) NOT NULL,
  country  CHAR(2) NOT NULL,
  timezone VARCHAR(50) NOT NULL
);

CREATE TABLE provider_api_logs (
  id          BIGSERIAL PRIMARY KEY,
  provider_id BIGINT NOT NULL REFERENCES providers(id),
  booking_id  BIGINT REFERENCES bookings(id),
  action      VARCHAR(30) NOT NULL,
  http_status INT,
  duration_ms INT,
  request     JSONB,  -- che dữ liệu cá nhân trước khi lưu
  response    JSONB,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE supplier_transactions (
  id          BIGSERIAL PRIMARY KEY,
  provider_id BIGINT NOT NULL REFERENCES providers(id),
  booking_id  BIGINT REFERENCES bookings(id),
  type        VARCHAR(10) NOT NULL CHECK (type IN ('DEPOSIT','TICKET','REFUND')),
  amount      NUMERIC(14,2) NOT NULL,  -- âm khi trừ tiền
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE refund_requests (
  id            BIGSERIAL PRIMARY KEY,
  booking_id    BIGINT NOT NULL REFERENCES bookings(id),
  type          VARCHAR(10) NOT NULL CHECK (type IN ('REFUND','CHANGE','CANCEL')),
  reason        TEXT,
  airline_fee   NUMERIC(14,2) NOT NULL DEFAULT 0,
  refund_amount NUMERIC(14,2),
  status        VARCHAR(10) NOT NULL DEFAULT 'PENDING'
    CHECK (status IN ('PENDING','APPROVED','REJECTED','DONE')),
  payment_id    BIGINT REFERENCES payments(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE pricing_rules (
  id           BIGSERIAL PRIMARY KEY,
  airline_code VARCHAR(3) REFERENCES airlines(code),  -- NULL = mọi hãng
  fee_type     VARCHAR(10) NOT NULL CHECK (fee_type IN ('FIXED','PERCENT')),
  fee_value    NUMERIC(14,2) NOT NULL,
  is_active    BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE vouchers (
  id             BIGSERIAL PRIMARY KEY,
  code           VARCHAR(30) NOT NULL UNIQUE,
  discount_type  VARCHAR(10) NOT NULL CHECK (discount_type IN ('FIXED','PERCENT')),
  discount_value NUMERIC(14,2) NOT NULL,
  max_discount   NUMERIC(14,2),
  min_order      NUMERIC(14,2) NOT NULL DEFAULT 0,
  usage_limit    INT,
  per_user_limit INT NOT NULL DEFAULT 1,
  starts_at      TIMESTAMPTZ NOT NULL,
  ends_at        TIMESTAMPTZ NOT NULL
);

CREATE TABLE voucher_redemptions (
  id              BIGSERIAL PRIMARY KEY,
  voucher_id      BIGINT NOT NULL REFERENCES vouchers(id),
  booking_id      BIGINT NOT NULL UNIQUE REFERENCES bookings(id),
  user_id         BIGINT REFERENCES users(id),
  discount_amount NUMERIC(14,2) NOT NULL,
  status          VARCHAR(10) NOT NULL DEFAULT 'RESERVED'
    CHECK (status IN ('RESERVED','USED','RELEASED'))
);

CREATE TABLE booking_ancillaries (
  id           BIGSERIAL PRIMARY KEY,
  booking_id   BIGINT NOT NULL REFERENCES bookings(id),
  passenger_id BIGINT NOT NULL REFERENCES passengers(id),
  segment_id   BIGINT REFERENCES flight_segments(id),
  type         VARCHAR(10) NOT NULL CHECK (type IN ('BAGGAGE','MEAL','SEAT')),
  description  VARCHAR(200),
  price        NUMERIC(14,2) NOT NULL
);

CREATE TABLE saved_passengers (
  id              BIGSERIAL PRIMARY KEY,
  user_id         BIGINT NOT NULL REFERENCES users(id),
  first_name      VARCHAR(100) NOT NULL,
  last_name       VARCHAR(100) NOT NULL,
  date_of_birth   DATE,
  document_number VARCHAR(30),
  document_expiry DATE
);

CREATE TABLE notifications (
  id         BIGSERIAL PRIMARY KEY,
  booking_id BIGINT REFERENCES bookings(id),
  channel    VARCHAR(10) NOT NULL CHECK (channel IN ('EMAIL','SMS')),
  template   VARCHAR(50) NOT NULL,
  status     VARCHAR(10) NOT NULL DEFAULT 'PENDING',
  sent_at    TIMESTAMPTZ
);

ALTER TABLE bookings
  ADD COLUMN provider_id     BIGINT REFERENCES providers(id),
  ADD COLUMN discount_amount NUMERIC(14,2) NOT NULL DEFAULT 0;
-- total_amount = fare_amount + service_fee + tiền dịch vụ thêm - discount_amount
```

## Thiết kế API

Backend cung cấp REST API dưới `/api/v1`. Frontend không bao giờ gọi thẳng nhà cung cấp.

```mermaid
sequenceDiagram
  participant FE as Khách (FE)
  participant BE as Backend
  participant PV as Provider API
  participant PG as Cổng thanh toán
  FE->>BE: 1. Tìm chuyến
  BE->>PV: lấy offer
  FE->>BE: 2. Đặt chỗ
  BE->>PV: giữ chỗ
  PV-->>BE: PNR, hạn giữ
  FE->>BE: 3. Thanh toán
  BE->>PG: tạo giao dịch
  PG-->>BE: 4. Webhook báo đã trả
  BE->>PV: 5. Xuất vé
  PV-->>BE: số vé
  BE-->>FE: 6. Gửi vé
```

### API cho khách, theo thứ tự nghiệp vụ

| Bước | API | Backend làm gì | Bảng ghi |
| --- | --- | --- | --- |
| 0 | `GET /airports?q=` | Gợi ý sân bay |  |
| 1 | `POST /flights/search` | Gọi provider, cộng phí, cache offer | `provider_api_logs` |
| 2 | `POST /offers/{offerId}/verify` | Kiểm tra lại giá và chỗ | `provider_api_logs` |
| 3 | `POST /vouchers/validate` | Tính thử tiền giảm, chưa trừ lượt |  |
| 4 | `POST /bookings` | Lưu đơn, giữ voucher, giữ chỗ | `bookings`, `passengers`, `flight_segments`, `voucher_redemptions` |
| 5 | `POST /bookings/{code}/payments` | Kiểm tra hạn giữ, trả link thanh toán | `payments` |
| 6 | `POST /webhooks/payments/{gateway}` | Xác thực chữ ký, chuyển PAID, đưa vào hàng đợi xuất vé | `webhook_events`, `payments`, `booking_events` |
| 7 | `GET /bookings/{code}` | Trả trạng thái, PNR, số vé |  |
| 8 | `POST /bookings/{code}/refund-requests` | Nhận yêu cầu hoàn, đổi, hủy | `refund_requests` |

Xuất vé **không có API cho khách**. Worker chạy nền sau bước 6: kiểm tra số dư, gọi provider, lưu `tickets` và `supplier_transactions`, gửi email.

### API tài khoản và quản trị

| API | Chức năng |
| --- | --- |
| `POST /auth/register`, `POST /auth/login` | Đăng ký, đăng nhập |
| `GET /me/bookings` | Lịch sử đặt vé |
| `GET /admin/bookings?status=` | Danh sách đơn, lọc đơn lỗi |
| `POST /admin/bookings/{code}/retry-ticketing` | Xuất lại vé lỗi |
| `PATCH /admin/refund-requests/{id}` | Duyệt hoặc từ chối hoàn vé |
| `POST /admin/vouchers`, `POST /admin/pricing-rules` | Quản lý voucher, phí |

### Ví dụ: tìm chuyến và đặt chỗ

```json
POST /api/v1/flights/search
{ "tripType": "ROUND_TRIP",
  "origin": "SGN", "destination": "HAN",
  "departDate": "2027-01-15", "returnDate": "2027-01-20",
  "passengers": { "adults": 2, "children": 1, "infants": 1 },
  "cabin": "ECONOMY" }

200 OK
{ "searchId": "sr_789",
  "filters": { "minPrice": 5200000, "maxPrice": 14800000,
               "airlines": ["VN", "VJ"] },
  "offers": [ {
    "offerId": "off_123", "totalAmount": 7400000, "currency": "VND",
    "holdable": true, "expiresAt": "2026-12-22T14:00:00+07:00",
    "slices": [
      { "airline": "VN", "flightNumber": "VN220", "stops": 0,
        "departAt": "2027-01-15T08:00:00+07:00",
        "arriveAt": "2027-01-15T10:10:00+07:00" },
      { "airline": "VN", "flightNumber": "VN253", "stops": 0,
        "departAt": "2027-01-20T15:00:00+07:00",
        "arriveAt": "2027-01-20T17:10:00+07:00" } ] } ] }
```

```json
POST /api/v1/bookings
Idempotency-Key: 7f9c2a10-...
{ "offerId": "off_123",
  "contact": { "email": "a@example.com", "phone": "0900000000" },
  "passengers": [ { "type": "ADT", "firstName": "AN", "lastName": "NGUYEN",
                    "dateOfBirth": "1995-05-01" } ],
  "voucherCode": "TET2027" }

201 Created
{ "code": "BK7Q2M", "status": "HELD", "pnr": "ABC123",
  "totalAmount": 1800000, "holdExpiresAt": "2026-12-22T20:00:00+07:00" }
```

### Màn hình tìm kiếm

Màn hình này dùng ba loại dữ liệu, mỗi loại xử lý khác nhau.

| Trên giao diện | Loại | API | Xử lý |
| --- | --- | --- | --- |
| Sân bay đi/đến, một chiều/khứ hồi, ngày đi/về, số khách theo loại, hạng ghế | Tiêu chí tìm | `POST /flights/search` | Gọi provider |
| Khoảng giá, hãng, giờ bay, số điểm dừng, sắp xếp | Bộ lọc | `GET /flights/search/{searchId}/offers` | Lọc trên cache Redis |
| Hành lý ký gửi, suất ăn, ghế | Dịch vụ thêm | `GET /offers/{offerId}/ancillaries` | Lấy sau khi chọn chuyến |

```
GET /api/v1/flights/search/sr_789/offers
    ?minPrice=5000000&maxPrice=9000000&airlines=VN,VJ
    &maxStops=0&departFrom=06:00&departTo=12:00
    &sort=price_asc&page=1
```

Cache kết quả 10–15 phút và không quá hạn của offer.

**Kiểm tra đầu vào**

- Điểm đi khác điểm đến, ngày đi không ở quá khứ.
- Khứ hồi phải có `returnDate`, không trước ngày đi.
- Ít nhất 1 người lớn, số em bé không vượt số người lớn.
- Giới hạn số khách mỗi lần đặt (thường là 9).

**Người cao tuổi:** bản đầu chỉ có `ADT`, `CHD`, `INF`. Chỉ thêm loại riêng khi provider có giá cho nhóm này, và sửa ràng buộc `passengers.type`.

**Dịch vụ thêm khi đặt:** `POST /bookings` nhận thêm mảng dưới đây. FE chỉ gửi mã dịch vụ, BE tự tính giá và lưu vào `booking_ancillaries`.

```json
"ancillaries": [
  { "passengerIndex": 0, "sliceIndex": 0, "serviceId": "bag_20kg" }
]
```

```sql
ALTER TABLE booking_ancillaries ADD COLUMN service_code VARCHAR(100) NOT NULL;
```


### Mã lỗi nghiệp vụ

| HTTP | Mã | Khi nào | FE nên làm |
| --- | --- | --- | --- |
| 409 | `PRICE_CHANGED` | Giá khác lúc tìm | Hiện giá mới, hỏi lại khách |
| 409 | `SOLD_OUT` | Hết chỗ | Quay lại tìm chuyến |
| 410 | `OFFER_EXPIRED` | Offer quá hạn | Tìm lại |
| 410 | `HOLD_EXPIRED` | Quá hạn giữ chỗ | Đặt đơn mới |
| 422 | `VOUCHER_INVALID` | Mã sai, hết hạn, hết lượt | Bỏ mã hoặc nhập mã khác |
| 502 | `PROVIDER_ERROR` | Provider lỗi | Cho thử lại |

### Quy tắc nghiệp vụ cho BE

- Giá luôn do backend tính, không nhận giá từ frontend.
- `POST /bookings` bắt buộc có `Idempotency-Key` (lưu ở Redis) để không tạo đơn trùng.
- Provider timeout khi giữ chỗ hoặc xuất vé: tra trạng thái trước khi gọi lại.
- Khách vãng lai xem đơn bằng link có token gửi qua email, không chỉ bằng mã đơn.
- Vé không giữ chỗ được (`holdable: false`): đơn ở CREATED, thanh toán xong mới đặt và xuất vé.

## Yêu cầu phi chức năng và câu hỏi mở

- **Chống trùng:** khóa dòng `bookings` khi đổi trạng thái; webhook lặp lại chỉ xử lý một lần.
- **Hết hạn giữ chỗ:** job chạy mỗi phút chuyển đơn quá hạn sang EXPIRED. Tiền về sau đó thì hoàn lại.
- **Bảo mật:** HTTPS, mã hóa số giấy tờ, không lưu dữ liệu thẻ.
- **Truy vết:** mọi lần đổi trạng thái ghi vào `booking_events`.

**Câu hỏi cần chốt**

- [ ] Dùng nhà cung cấp API nào?
- [ ] Bán vé nội địa, quốc tế hay cả hai?
- [ ] Dùng cổng thanh toán nào?
- [ ] Phí dịch vụ tính cố định hay theo phần trăm?
