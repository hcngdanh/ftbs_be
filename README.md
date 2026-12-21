# JavaBEL

Backend Java cơ bản: Spring Boot 4.2, Java 25, Maven, Spring Data JPA, PostgreSQL (test dùng H2).

## Chạy

Cần PostgreSQL có database `javabel`, user `javabel`. Copy `.env.example` thành `.env`
(đã gitignore) rồi điền `DB_PASSWORD`. Biến môi trường thật (CI, VPS) sẽ ghi đè giá trị trong `.env`.

```bash
./mvnw spring-boot:run      # PowerShell: .\mvnw.cmd spring-boot:run
./mvnw test
```

## Endpoint

| Method | URL | Mô tả |
|---|---|---|
| GET | /api/products?keyword=&page=0&size=20&sort=id | Danh sách (phân trang, tìm theo tên) |
| GET | /api/products/{id} | Chi tiết |
| POST | /api/products | Tạo mới |
| PUT | /api/products/{id} | Cập nhật |
| DELETE | /api/products/{id} | Xoá |
| GET | /actuator/health | Health check |

Ví dụ body:

```json
{ "name": "Laptop", "description": "Dev machine", "price": 1500.00, "quantity": 3 }
```
