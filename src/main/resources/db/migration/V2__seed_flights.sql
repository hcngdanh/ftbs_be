-- Dữ liệu chuyến bay mẫu cho 3 hãng: VNA, VJ, SPA (hãng = tiền tố của flight_code).
--
-- Giờ bay tính theo ngày chạy migration (giờ Việt Nam), nên dữ liệu luôn nằm ở tương lai
-- ngay sau khi reset DB: `docker compose down -v; docker compose up -d`.
--
-- Phần 1: lịch bay thường, mỗi tuyến/hãng một chuyến mỗi ngày, 14 ngày tới.
-- Phần 2: chuyến còn ít ghế, id cố định, dùng để test race condition khi giữ chỗ.

-- ---------------------------------------------------------------------------
-- Phần 1: lịch bay thường
-- ---------------------------------------------------------------------------
WITH schedule (flight_code, origin, destination, dep_time, base_price, total_seats) AS (
    VALUES
        -- VNA: giá cao hơn, A321 184 ghế / A350 305 ghế
        ('VNA201', 'SGN', 'HAN', TIME '06:00', 2350000, 305),
        ('VNA210', 'HAN', 'SGN', TIME '08:00', 2350000, 305),
        ('VNA121', 'SGN', 'DAD', TIME '07:30', 1650000, 184),
        ('VNA122', 'DAD', 'SGN', TIME '10:30', 1650000, 184),
        ('VNA159', 'HAN', 'DAD', TIME '09:15', 1550000, 184),
        ('VNA1823','SGN', 'PQC', TIME '11:00', 1450000, 184),
        ('VNA1231','HAN', 'PQC', TIME '13:20', 2150000, 184),

        -- VJ: giá rẻ, A321 230 ghế
        ('VJ121',  'SGN', 'HAN', TIME '05:45', 1290000, 230),
        ('VJ124',  'HAN', 'SGN', TIME '19:40', 1290000, 230),
        ('VJ621',  'SGN', 'DAD', TIME '06:10', 890000,  230),
        ('VJ622',  'DAD', 'SGN', TIME '21:05', 890000,  230),
        ('VJ513',  'HAN', 'DAD', TIME '14:35', 850000,  230),
        ('VJ321',  'SGN', 'PQC', TIME '16:50', 690000,  230),
        ('VJ777',  'HAN', 'CXR', TIME '12:25', 1090000, 230),

        -- SPA: giá trung bình, A321 203 ghế, tập trung tuyến Phú Quốc
        ('SPA101', 'SGN', 'PQC', TIME '08:40', 990000,  203),
        ('SPA102', 'PQC', 'SGN', TIME '11:30', 990000,  203),
        ('SPA201', 'HAN', 'PQC', TIME '07:05', 1890000, 203),
        ('SPA202', 'PQC', 'HAN', TIME '15:20', 1890000, 203),
        ('SPA301', 'SGN', 'HAN', TIME '17:15', 1690000, 203),
        ('SPA401', 'DAD', 'PQC', TIME '10:10', 1350000, 203)
),
days AS (
    SELECT generate_series(1, 14) AS day_offset
)
INSERT INTO flights (flight_code, origin, destination, departure_at, base_price, total_seats, available_seats)
SELECT
    s.flight_code,
    s.origin,
    s.destination,
    ((date_trunc('day', now() AT TIME ZONE 'Asia/Ho_Chi_Minh')
        + d.day_offset * INTERVAL '1 day' + s.dep_time) AT TIME ZONE 'Asia/Ho_Chi_Minh'),
    -- Giá dao động theo ngày (0%, +10%, +20%), cuối tuần thêm 15%
    round(s.base_price
          * (1 + (d.day_offset % 3) * 0.10)
          * CASE WHEN extract(isodow FROM now() + d.day_offset * INTERVAL '1 day') IN (5, 6, 7)
                 THEN 1.15 ELSE 1 END, -3),
    s.total_seats,
    -- Ghế trống giảm dần khi gần ngày bay, lệch nhau giữa các chuyến
    s.total_seats - least(s.total_seats - 10,
                          ((15 - d.day_offset) * 9 + abs(hashtext(s.flight_code)) % 40))
FROM schedule s
CROSS JOIN days d;

-- ---------------------------------------------------------------------------
-- Phần 2: chuyến còn ít ghế để test race condition (id cố định, khởi hành sau 3 ngày)
--
--   ...0001  VNA còn 1 ghế      -> N request giữ 1 ghế cùng lúc: đúng 1 thành công
--   ...0002  VJ  còn 2 ghế      -> N request giữ 1 ghế: đúng 2 thành công
--   ...0003  SPA còn 3 ghế      -> request giữ 2 ghế song song: chỉ 1 thành công, còn 1 ghế
--   ...0004  VJ  còn 5 ghế      -> nhiều request với số ghế khác nhau, tổng không vượt 5
--   ...0005  VNA hết ghế (0)    -> luôn bị từ chối (SOLD_OUT / 409)
--   ...0006  SPA tổng 1 ghế     -> chuyến 1 ghế, hold rồi expire rồi hold lại
-- ---------------------------------------------------------------------------
INSERT INTO flights (id, flight_code, origin, destination, departure_at, base_price, total_seats, available_seats)
SELECT v.id, v.flight_code, v.origin, v.destination,
       ((date_trunc('day', now() AT TIME ZONE 'Asia/Ho_Chi_Minh')
           + INTERVAL '3 days' + v.dep_time) AT TIME ZONE 'Asia/Ho_Chi_Minh'),
       v.base_price, v.total_seats, v.available_seats
FROM (VALUES
    ('00000000-0000-0000-0000-000000000001'::uuid, 'VNA9001', 'SGN', 'HAN', TIME '22:00', 2590000, 305, 1),
    ('00000000-0000-0000-0000-000000000002'::uuid, 'VJ9002',  'SGN', 'HAN', TIME '22:30', 1490000, 230, 2),
    ('00000000-0000-0000-0000-000000000003'::uuid, 'SPA9003', 'SGN', 'PQC', TIME '20:15', 1190000, 203, 3),
    ('00000000-0000-0000-0000-000000000004'::uuid, 'VJ9004',  'HAN', 'DAD', TIME '21:45', 990000,  230, 5),
    ('00000000-0000-0000-0000-000000000005'::uuid, 'VNA9005', 'HAN', 'SGN', TIME '23:10', 2590000, 184, 0),
    ('00000000-0000-0000-0000-000000000006'::uuid, 'SPA9006', 'DAD', 'PQC', TIME '19:00', 1350000, 1,   1)
) AS v (id, flight_code, origin, destination, dep_time, base_price, total_seats, available_seats);
