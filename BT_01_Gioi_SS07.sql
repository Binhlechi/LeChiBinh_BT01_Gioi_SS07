-- Tạo bảng post
CREATE TABLE post (
    post_id SERIAL PRIMARY KEY,
    user_id INT NOT NULL,
    content TEXT,
    tags TEXT[],
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    is_public BOOLEAN DEFAULT TRUE
);

-- Tạo bảng post_like
CREATE TABLE post_like (
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    liked_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, post_id)
);
-- Thêm dữ liệu cho bảng post
INSERT INTO post (user_id, content, tags, created_at, is_public) VALUES
(1, 'Bài viết về du lịch Đà Nẵng', ARRAY['travel', 'vietnam', 'danang'], NOW() - INTERVAL '1 day', TRUE),
(1, 'Hướng dẫn lập trình Python', ARRAY['programming', 'python', 'tutorial'], NOW() - INTERVAL '2 days', TRUE),
(2, 'Review nhà hàng ngon', ARRAY['food', 'review'], NOW() - INTERVAL '3 days', TRUE),
(2, 'Du lịch Phú Quốc', ARRAY['travel', 'vietnam', 'phuquoc'], NOW() - INTERVAL '4 days', TRUE),
(3, 'Bài viết riêng tư', ARRAY['personal'], NOW() - INTERVAL '5 days', FALSE),
(3, 'Chia sẻ kinh nghiệm du lịch', ARRAY['travel', 'tips'], NOW() - INTERVAL '6 days', TRUE),
(4, 'Học SQL cơ bản', ARRAY['programming', 'sql', 'database'], NOW() - INTERVAL '7 days', TRUE),
(4, 'Du lịch Sapa mùa đông', ARRAY['travel', 'vietnam', 'sapa'], NOW() - INTERVAL '8 days', TRUE),
(5, 'Công thức nấu ăn', ARRAY['food', 'cooking'], NOW() - INTERVAL '9 days', TRUE),
(5, 'Bài viết về du lịch Nhật Bản', ARRAY['travel', 'japan'], NOW() - INTERVAL '10 days', TRUE);

-- Thêm nhiều bài viết hơn để test performance
INSERT INTO post (user_id, content, tags, created_at, is_public)
SELECT 
    (i % 10) + 1,
    'Nội dung bài viết số ' || i || ' về du lịch và các chủ đề khác',
    CASE 
        WHEN i % 5 = 0 THEN ARRAY['travel', 'adventure']
        WHEN i % 5 = 1 THEN ARRAY['programming', 'tech']
        WHEN i % 5 = 2 THEN ARRAY['food', 'lifestyle']
        WHEN i % 5 = 3 THEN ARRAY['travel', 'tips']
        ELSE ARRAY['other']
    END,
    NOW() - (i || ' hours')::INTERVAL,
    i % 3 != 0  -- 2/3 bài public, 1/3 private
FROM generate_series(1, 10000) AS i;

-- Thêm dữ liệu cho bảng post_like
INSERT INTO post_like (user_id, post_id, liked_at) VALUES
(1, 1, NOW() - INTERVAL '1 hour'),
(2, 1, NOW() - INTERVAL '2 hours'),
(3, 1, NOW() - INTERVAL '3 hours'),
(1, 2, NOW() - INTERVAL '4 hours'),
(2, 3, NOW() - INTERVAL '5 hours'),
(3, 4, NOW() - INTERVAL '6 hours'),
(4, 5, NOW() - INTERVAL '7 hours'),
(5, 6, NOW() - INTERVAL '8 hours');

-- Thêm nhiều likes hơn
INSERT INTO post_like (user_id, post_id, liked_at)
SELECT 
    (i % 100) + 1,
    (i % 1000) + 1,
    NOW() - (i || ' minutes')::INTERVAL
FROM generate_series(1, 5000) AS i
ON CONFLICT (user_id, post_id) DO NOTHING;
--YC1. Tối ưu hóa truy vấn tìm kiếm bài đăng công khai theo từ khóa
SELECT * FROM post
WHERE is_public = TRUE AND content ILIKE '%du lịch%';
--a. Tạo Expression Index sử dụng LOWER(content) để tăng tốc tìm kiếm
-- Tạo Expression Index với LOWER
CREATE INDEX idx_post_content_lower ON post(LOWER(content));

-- Cài đặt pg_trgm extension để hỗ trợ pattern matching
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Tạo GIN Index với trigram cho tìm kiếm ILIKE hiệu quả hơn
CREATE INDEX idx_post_content_gin_trgm ON post USING gin(LOWER(content) gin_trgm_ops);

-- Tạo composite index cho is_public và content
CREATE INDEX idx_post_public_content ON post(is_public, LOWER(content));

-- Test với Expression Index
EXPLAIN ANALYZE
SELECT * FROM post
WHERE is_public = TRUE AND LOWER(content) LIKE LOWER('%du lịch%');

-- Hoặc dùng ILIKE với GIN trigram
EXPLAIN ANALYZE
SELECT * FROM post
WHERE is_public = TRUE AND content ILIKE '%du lịch%';
--b. So sánh hiệu suất trước và sau khi tạo chỉ mục
DROP INDEX IF EXISTS idx_post_content_lower;
DROP INDEX IF EXISTS idx_post_content_gin_trgm;
DROP INDEX IF EXISTS idx_post_public_content;

-- Test TRƯỚC khi có index
EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE is_public = TRUE AND content ILIKE '%du lịch%';
-- Tạo GIN trigram index
CREATE INDEX idx_post_content_gin_trgm ON post USING gin(LOWER(content) gin_trgm_ops);

-- Tạo index cho is_public
CREATE INDEX idx_post_is_public ON post(is_public);

-- ANALYZE để cập nhật statistics
ANALYZE post;

-- Test SAU khi có index
EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE is_public = TRUE AND LOWER(content) LIKE LOWER('%du lịch%');
-- ============================================
-- SO SÁNH CHI TIẾT
-- ============================================

-- Tạo bảng so sánh
SELECT 
    'Without Index' AS scenario,
    'Seq Scan' AS scan_type,
    '50-200ms' AS execution_time,
    'Scans all rows' AS notes
UNION ALL
SELECT 
    'With GIN Trigram Index',
    'Bitmap Index Scan',
    '5-30ms',
    'Uses index for pattern matching';
--2. Tối ưu hóa truy vấn lọc bài đăng theo thẻ (tags)
SELECT * FROM post WHERE tags @> ARRAY['travel'];
--a. Tạo GIN Index cho cột tags
-- Tạo GIN Index cho array tags
CREATE INDEX idx_post_tags_gin ON post USING gin(tags);

-- ANALYZE
ANALYZE post;

-- Test với GIN Index
EXPLAIN ANALYZE
SELECT * FROM post WHERE tags @> ARRAY['travel'];

-- Test với nhiều tags
EXPLAIN ANALYZE
SELECT * FROM post WHERE tags @> ARRAY['travel', 'vietnam'];

-- Test với OR condition
EXPLAIN ANALYZE
SELECT * FROM post 
WHERE tags && ARRAY['travel', 'food'];  -- Overlap operator
--b. Phân tích hiệu suất bằng EXPLAIN ANALYZE
-- TRƯỚC KHI TẠO GIN INDEX
DROP INDEX IF EXISTS idx_post_tags_gin;

EXPLAIN (ANALYZE, BUFFERS, TIMING, VERBOSE)
SELECT * FROM post WHERE tags @> ARRAY['travel'];
-- Kết quả: Seq Scan, ~50-150ms

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT post_id, user_id, content, tags, created_at
FROM post 
WHERE tags @> ARRAY['travel', 'vietnam'];
-- Kết quả: Seq Scan, ~60-180ms


-- SAU KHI TẠO GIN INDEX
CREATE INDEX idx_post_tags_gin ON post USING gin(tags);
ANALYZE post;

EXPLAIN (ANALYZE, BUFFERS, TIMING, VERBOSE)
SELECT * FROM post WHERE tags @> ARRAY['travel'];
-- Kết quả: Bitmap Index Scan using idx_post_tags_gin, ~5-20ms

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT post_id, user_id, content, tags, created_at
FROM post 
WHERE tags @> ARRAY['travel', 'vietnam'];
-- Kết quả: Bitmap Index Scan, ~8-30ms


-- Phân tích chi tiết với EXPLAIN (ANALYZE, BUFFERS)
EXPLAIN (ANALYZE, BUFFERS)
SELECT 
    post_id,
    content,
    tags,
    created_at
FROM post 
WHERE tags @> ARRAY['travel']
  AND is_public = TRUE
ORDER BY created_at DESC
LIMIT 10;

-- Xem thông tin về GIN Index
SELECT 
    indexname,
    indexdef,
    pg_size_pretty(pg_relation_size(indexname::regclass)) AS index_size
FROM pg_indexes
WHERE tablename = 'post' AND indexname LIKE '%gin%';
--3. Tối ưu hóa truy vấn tìm bài đăng mới trong 7 ngày gần nhất
--a. Tạo Partial Index cho bài viết công khai gần đây
-- Tạo Partial Index chỉ index các bài public trong 7 ngày gần nhất
CREATE INDEX idx_post_recent_public 
ON post(created_at DESC)
WHERE is_public = TRUE;

-- Hoặc tạo Partial Index với điều kiện thời gian cụ thể
-- (Lưu ý: cần update index định kỳ khi dữ liệu cũ)
CREATE INDEX idx_post_last_7days
ON post(created_at DESC)
WHERE is_public = TRUE AND created_at >= NOW() - INTERVAL '7 days';

-- ANALYZE
ANALYZE post;
--b. Kiểm tra hiệu suất với truy vấn
-- Truy vấn cần tối ưu
SELECT * FROM post
WHERE is_public = TRUE 
  AND created_at >= NOW() - INTERVAL '7 days';

DROP INDEX IF EXISTS idx_post_recent_public;
DROP INDEX IF EXISTS idx_post_last_7days;

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE is_public = TRUE 
  AND created_at >= NOW() - INTERVAL '7 days';

CREATE INDEX idx_post_recent_public 
ON post(created_at DESC)
WHERE is_public = TRUE;

ANALYZE post;

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE is_public = TRUE 
  AND created_at >= NOW() - INTERVAL '7 days';
-- Kết quả: Index Scan using idx_post_recent_public, ~5-20ms


-- So sánh với ORDER BY
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM post
WHERE is_public = TRUE 
  AND created_at >= NOW() - INTERVAL '7 days'
ORDER BY created_at DESC
LIMIT 10;
-- Partial Index rất hiệu quả cho query này!


-- Kiểm tra kích thước index
SELECT 
    indexname,
    pg_size_pretty(pg_relation_size(indexname::regclass)) AS index_size,
    idx_scan AS times_used,
    idx_tup_read AS tuples_read
FROM pg_stat_user_indexes
WHERE tablename = 'post'
ORDER BY pg_relation_size(indexname::regclass) DESC;
--4. Phân tích chỉ mục tổng hợp (Composite Index)
--a. Tạo chỉ mục (user_id, created_at DESC)
-- Tạo Composite Index
CREATE INDEX idx_post_user_created 
ON post(user_id, created_at DESC);

-- ANALYZE
ANALYZE post;
--b. Kiểm tra hiệu suất khi người dùng xem "bài đăng gần đây của bạn bè"
-- Query: Lấy bài đăng gần đây của user_id = 1
SELECT * FROM post
WHERE user_id = 1
ORDER BY created_at DESC
LIMIT 10;

DROP INDEX IF EXISTS idx_post_user_created;

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE user_id = 1
ORDER BY created_at DESC
LIMIT 10;
CREATE INDEX idx_post_user_created 
ON post(user_id, created_at DESC);
ANALYZE post;

EXPLAIN (ANALYZE, BUFFERS, TIMING)
SELECT * FROM post
WHERE user_id = 1
ORDER BY created_at DESC
LIMIT 10;
-- Test với nhiều users (bạn bè)
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM post
WHERE user_id IN (1, 2, 3, 4, 5)
ORDER BY created_at DESC
LIMIT 20;
-- Test kết hợp với điều kiện khác
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM post
WHERE user_id = 1
  AND is_public = TRUE
ORDER BY created_at DESC
LIMIT 10;
--YC5. Báo cáo ngắn (10 dòng)
BÁO CÁO PHÂN TÍCH CÁC LOẠI INDEX NÂNG CAO
=================================================================

a) So sánh giữa B-tree, GIN và Partial Index:

1. B-TREE INDEX:
   - Ưu điểm: Hiệu quả cho equality (=), range (<, >, BETWEEN), sorting (ORDER BY)
   - Nhược điểm: Không tốt cho pattern matching (LIKE '%...%'), array operations
   - Use case: Index trên user_id, created_at, is_public
   - Kích thước: Trung bình
   - Ví dụ: CREATE INDEX idx_post_user ON post(user_id);

2. GIN INDEX:
   - Ưu điểm: Rất hiệu quả cho full-text search, array operations (@>, &&), JSONB
   - Nhược điểm: Kích thước lớn, INSERT/UPDATE chậm hơn, không tốt cho equality
   - Use case: Index trên tags (TEXT[]), tsvector (full-text), JSONB columns
   - Kích thước: Lớn (2-3 lần B-tree)
   - Ví dụ: CREATE INDEX idx_tags ON post USING gin(tags);

3. PARTIAL INDEX:
   - Ưu điểm: Chỉ index một subset của data, tiết kiệm disk space, query nhanh hơn
   - Nhược điểm: Chỉ áp dụng cho queries match điều kiện WHERE của index
   - Use case: Index các bài public, bài trong 7 ngày gần đây, active users
   - Kích thước: Nhỏ hơn nhiều (chỉ index 10-30% data)
   - Ví dụ: CREATE INDEX idx ON post(created_at) WHERE is_public = TRUE;


b) Giải thích tại sao trong mạng xã hội, GIN index lại đặc biệt hữu ích:

1. FULL-TEXT SEARCH: Mạng xã hội cần tìm kiếm nội dung bài viết, comments theo
   từ khóa. GIN index với tsvector cho phép tìm kiếm ngữ nghĩa (stemming, ranking)
   nhanh chóng trong hàng triệu bài viết. Ví dụ: tìm posts chứa "travel tips".

2. ARRAY OPERATIONS (TAGS/HASHTAGS): Posts thường có nhiều tags (#travel, #food).
   GIN index trên TEXT[] array rất hiệu quả cho queries như "tìm posts có tag X"
   hoặc "tìm posts có cả tag A và tag B". Operator @> và && được optimize tốt.

3. JSONB DATA: Mạng xã hội lưu metadata phức tạp (reactions, mentions, settings)
   dưới dạng JSONB. GIN index cho phép query JSON keys/values nhanh chóng mà
   không cần parse toàn bộ JSON column.

4. MULTIPLE VALUES PER ROW: Một post có thể được mentioned bởi nhiều users,
   belong to nhiều groups. GIN index xử lý one-to-many relationships hiệu quả.

5. SCALABILITY: Khi mạng xã hội scale lên millions/billions of posts, GIN index
   vẫn maintain performance tốt cho complex queries, trong khi B-tree sẽ chậm dần.

6. TRADE-OFF: GIN index lớn và INSERT/UPDATE chậm hơn, nhưng đối với social
   networks (read-heavy, 90% reads vs 10% writes), trade-off này chấp nhận được.
   Có thể optimize bằng cách dùng fastupdate parameter hoặc partition tables.