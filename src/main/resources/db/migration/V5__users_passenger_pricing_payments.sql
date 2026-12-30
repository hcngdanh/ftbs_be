-- ---------------------------------------------------------------------------
-- Tài khoản và hồ sơ hành khách đã lưu
-- ---------------------------------------------------------------------------
CREATE TABLE users (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email              VARCHAR(255) NOT NULL,
    phone              VARCHAR(20)  NULL,
    password_hash      VARCHAR(255) NULL,
    full_name          VARCHAR(128) NULL,
    role               VARCHAR(16)  NOT NULL DEFAULT 'CUSTOMER' CHECK (role IN ('CUSTOMER', 'STAFF', 'ADMIN')),
    status             VARCHAR(16)  NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'LOCKED', 'DELETED')),
    email_verified_at  TIMESTAMPTZ  NULL,
    last_login_at      TIMESTAMPTZ  NULL,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX uq_users_email ON users (lower(email));
CREATE UNIQUE INDEX uq_users_phone ON users (phone) WHERE phone IS NOT NULL;

CREATE TABLE user_travelers (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id          UUID         NOT NULL REFERENCES users(id),
    title            VARCHAR(4)   NOT NULL CHECK (title IN ('MR', 'MRS', 'MS', 'MSTR', 'MISS')),
    first_name       VARCHAR(64)  NOT NULL,
    last_name        VARCHAR(64)  NOT NULL,
    gender           CHAR(1)      NOT NULL CHECK (gender IN ('M', 'F')),
    date_of_birth    DATE         NOT NULL,
    nationality      CHAR(2)      NOT NULL,
    document_type    VARCHAR(24)  NULL CHECK (document_type IN ('NATIONAL_ID', 'PASSPORT', 'BIRTH_CERTIFICATE')),
    document_number  VARCHAR(32)  NULL,
    document_expiry  DATE         NULL,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_user_travelers_user ON user_travelers (user_id);

-- ---------------------------------------------------------------------------
-- Booking: khách vãng lai được đặt (user_id NULL), trạng thái đầy đủ, tổng tiền
-- ---------------------------------------------------------------------------
ALTER TABLE bookings ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE bookings ALTER COLUMN user_id TYPE UUID USING user_id::uuid;
ALTER TABLE bookings ADD CONSTRAINT fk_bookings_user FOREIGN KEY (user_id) REFERENCES users(id);

ALTER TABLE bookings DROP CONSTRAINT bookings_status_check;
ALTER TABLE bookings ADD CONSTRAINT ck_bookings_status CHECK (status IN
    ('HOLD', 'CONFIRMED', 'TICKETING_FAILED', 'EXPIRED', 'CANCELLED', 'REFUNDED'));

ALTER TABLE bookings DROP COLUMN seats_count;
ALTER TABLE bookings RENAME COLUMN locked_price TO total_amount;
ALTER TABLE bookings RENAME CONSTRAINT bookings_locked_price_check TO ck_bookings_total_amount;

-- ---------------------------------------------------------------------------
-- Giá theo loại khách: trẻ em theo tỉ lệ giá người lớn, em bé theo tỉ lệ hoặc giá cố định
-- ---------------------------------------------------------------------------
ALTER TABLE fare_classes
    ADD COLUMN child_fare_rate   NUMERIC(4,3)  NOT NULL DEFAULT 1 CHECK (child_fare_rate > 0 AND child_fare_rate <= 1),
    ADD COLUMN infant_fare_rate  NUMERIC(4,3)  NULL CHECK (infant_fare_rate >= 0 AND infant_fare_rate <= 1),
    ADD COLUMN infant_fixed_fare NUMERIC(12,2) NULL CHECK (infant_fixed_fare >= 0);

UPDATE fare_classes fc
SET child_fare_rate   = v.child_rate,
    infant_fare_rate  = v.infant_rate,
    infant_fixed_fare = v.infant_fixed
FROM airlines a,
     (VALUES ('VNA', 0.900, 0.100, NULL::numeric),
             ('VJ',  1.000, NULL,  150000),
             ('SPA', 0.900, NULL,  100000)) AS v (airline_code, child_rate, infant_rate, infant_fixed)
WHERE a.id = fc.airline_id AND a.code = v.airline_code;

ALTER TABLE fare_classes ADD CONSTRAINT ck_fare_classes_infant_fare
    CHECK ((infant_fare_rate IS NULL) <> (infant_fixed_fare IS NULL));

-- Em bé có coupon và giá riêng nhưng không chiếm ghế, không trừ tồn kho
ALTER TABLE booking_items
    ADD COLUMN occupies_seat BOOLEAN NOT NULL DEFAULT TRUE,
    ADD CONSTRAINT ck_booking_items_seat_holder CHECK (occupies_seat OR seat_number IS NULL);

-- ---------------------------------------------------------------------------
-- Thanh toán và hoàn tiền
-- ---------------------------------------------------------------------------
CREATE TABLE payments (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id       UUID          NOT NULL REFERENCES bookings(id),
    purpose          VARCHAR(16)   NOT NULL DEFAULT 'BOOKING'
        CHECK (purpose IN ('BOOKING', 'ANCILLARY', 'CHANGE_FEE')),
    provider         VARCHAR(32)   NOT NULL,
    method           VARCHAR(16)   NOT NULL CHECK (method IN ('CARD', 'BANK_TRANSFER', 'E_WALLET', 'QR')),
    provider_txn_id  VARCHAR(128)  NULL,
    amount           NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    currency         CHAR(3)       NOT NULL DEFAULT 'VND',
    status           VARCHAR(16)   NOT NULL DEFAULT 'PENDING'
        CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED', 'CANCELLED', 'EXPIRED')),
    failure_reason   VARCHAR(255)  NULL,
    expires_at       TIMESTAMPTZ   NULL,
    paid_at          TIMESTAMPTZ   NULL,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_payments_provider_txn UNIQUE (provider, provider_txn_id),
    CONSTRAINT ck_payments_paid_at CHECK ((status = 'SUCCEEDED') = (paid_at IS NOT NULL))
);

CREATE INDEX idx_payments_booking ON payments (booking_id, created_at DESC);

-- Chặn thu tiền vé hai lần cho cùng một booking
CREATE UNIQUE INDEX uq_payments_one_booking_charge
    ON payments (booking_id) WHERE status = 'SUCCEEDED' AND purpose = 'BOOKING';

ALTER TABLE payment_events ADD COLUMN payment_id UUID NULL REFERENCES payments(id);

CREATE TABLE refunds (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id          UUID          NOT NULL REFERENCES bookings(id),
    payment_id          UUID          NOT NULL REFERENCES payments(id),
    ticket_id           UUID          NULL REFERENCES tickets(id),
    amount              NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    refund_fee          NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (refund_fee >= 0),
    reason              VARCHAR(24)   NOT NULL CHECK (reason IN
        ('CUSTOMER_REQUEST', 'FLIGHT_CANCELLED', 'SCHEDULE_CHANGE', 'TICKETING_FAILED', 'DUPLICATE_PAYMENT', 'OTHER')),
    note                TEXT          NULL,
    status              VARCHAR(16)   NOT NULL DEFAULT 'REQUESTED' CHECK (status IN
        ('REQUESTED', 'APPROVED', 'PROCESSING', 'SUCCEEDED', 'FAILED', 'REJECTED')),
    provider_refund_id  VARCHAR(128)  NULL,
    requested_by        UUID          NULL REFERENCES users(id),
    requested_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    processed_at        TIMESTAMPTZ   NULL,
    created_at          TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_refunds_booking ON refunds (booking_id);
CREATE INDEX idx_refunds_payment ON refunds (payment_id);
