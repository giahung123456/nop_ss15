-- ======================================================
-- DỰ ÁN: MINI SOCIAL NETWORK
-- SINH VIÊN: ĐỖ GIA HƯNG
-- MỤC TIÊU: THỰC HÀNH TRIGGER, TRANSACTION, PROCEDURE
-- ======================================================

-- 1. XÓA DATABASE CŨ (NẾU CÓ) VÀ TẠO MỚI
DROP DATABASE IF EXISTS MiniSocialNetwork;
CREATE DATABASE MiniSocialNetwork;
USE MiniSocialNetwork;

-- 2. TẠO CÁC BẢNG DỮ LIỆU CƠ BẢN
-- Bảng Người dùng
CREATE TABLE Users (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    username VARCHAR(50) UNIQUE NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Bảng Bài viết (Bổ sung like_count cho Bài 3)
CREATE TABLE Posts (
    post_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT,
    content TEXT NOT NULL,
    like_count INT DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE
);

-- Bảng Bình luận
CREATE TABLE Comments (
    comment_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT,
    user_id INT,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (post_id) REFERENCES Posts(post_id) ON DELETE CASCADE,
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE
);

-- Bảng Lượt thích
CREATE TABLE Likes (
    user_id INT,
    post_id INT,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, post_id),
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
    FOREIGN KEY (post_id) REFERENCES Posts(post_id) ON DELETE CASCADE
);

-- Bảng Bạn bè
CREATE TABLE Friends (
    user_id INT,
    friend_id INT,
    status VARCHAR(20) CHECK (status IN ('pending', 'accepted')) DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, friend_id),
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
    FOREIGN KEY (friend_id) REFERENCES Users(user_id) ON DELETE CASCADE
);

-- Bảng Log hệ thống (Phục vụ bài 1 & 2)
CREATE TABLE system_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    table_name VARCHAR(50),
    action VARCHAR(50),
    description TEXT,
    log_time DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- ======================================================
-- 3. CÀI ĐẶT TRIGGER
-- ======================================================

DELIMITER //

-- Trigger ghi log khi có User mới (Bài 1)
CREATE TRIGGER after_user_insert
AFTER INSERT ON Users
FOR EACH ROW
BEGIN
    INSERT INTO system_log(table_name, action, description)
    VALUES ('Users', 'INSERT', CONCAT('User mới: ', NEW.username));
END //

-- Trigger ghi log khi có Bài viết mới (Bài 2)
CREATE TRIGGER after_post_insert
AFTER INSERT ON Posts
FOR EACH ROW
BEGIN
    INSERT INTO system_log(table_name, action, description)
    VALUES ('Posts', 'INSERT', CONCAT('User ', NEW.user_id, ' đã đăng bài ID: ', NEW.post_id));
END //

-- Trigger tự động tăng like_count (Bài 3)
CREATE TRIGGER after_like_insert
AFTER INSERT ON Likes
FOR EACH ROW
BEGIN
    UPDATE Posts SET like_count = like_count + 1 WHERE post_id = NEW.post_id;
END //

-- Trigger tự động giảm like_count (Bài 3)
CREATE TRIGGER after_like_delete
AFTER DELETE ON Likes
FOR EACH ROW
BEGIN
    UPDATE Posts SET like_count = like_count - 1 WHERE post_id = OLD.post_id;
END //

DELIMITER ;

-- ======================================================
-- 4. CÀI ĐẶT STORED PROCEDURE & TRANSACTION
-- ======================================================

DELIMITER //

-- Bài 1: Đăng ký thành viên (Có kiểm tra trùng)
CREATE PROCEDURE sp_register_user(
    IN p_username VARCHAR(50), 
    IN p_password VARCHAR(255), 
    IN p_email VARCHAR(100)
)
BEGIN
    IF EXISTS (SELECT 1 FROM Users WHERE username = p_username OR email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Username hoặc Email đã tồn tại!';
    ELSE
        INSERT INTO Users(username, password, email) VALUES (p_username, p_password, p_email);
    END IF;
END //

-- Bài 2: Đăng bài viết (Kiểm tra content)
CREATE PROCEDURE sp_create_post(IN p_user_id INT, IN p_content TEXT)
BEGIN
    IF p_content IS NULL OR TRIM(p_content) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Nội dung bài viết không được để trống!';
    ELSE
        INSERT INTO Posts(user_id, content) VALUES (p_user_id, p_content);
    END IF;
END //

-- Bài 4: Gửi lời mời kết bạn (Kiểm tra hợp lệ)
CREATE PROCEDURE sp_send_friend_request(IN p_sender_id INT, IN p_receiver_id INT)
BEGIN
    IF p_sender_id = p_receiver_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Không thể tự gửi lời mời kết bạn cho chính mình!';
    ELSE
        INSERT INTO Friends(user_id, friend_id, status) VALUES (p_sender_id, p_receiver_id, 'pending');
    END IF;
END //

-- Bài 5 & 6: Chấp nhận kết bạn (Transaction + Mối quan hệ đối xứng)
CREATE PROCEDURE sp_accept_friend(IN p_user_id INT, IN p_friend_id INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        -- Cập nhật trạng thái hiện tại
        UPDATE Friends SET status = 'accepted' 
        WHERE user_id = p_user_id AND friend_id = p_friend_id;
        
        -- Tạo bản ghi ngược lại để đối xứng
        INSERT INTO Friends(user_id, friend_id, status) 
        VALUES (p_friend_id, p_user_id, 'accepted')
        ON DUPLICATE KEY UPDATE status = 'accepted';
    COMMIT;
END //

-- Bài 7 & 8: Xóa tài khoản (Transaction đảm bảo an toàn)
CREATE PROCEDURE sp_delete_user(IN p_user_id INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        -- Xóa mọi thứ liên quan đến User (Mặc dù đã có ON DELETE CASCADE, nhưng Transaction giúp kiểm soát lỗi)
        DELETE FROM Users WHERE user_id = p_user_id;
    COMMIT;
END //

DELIMITER ;

-- ======================================================
-- 5. KỊCH BẢN KIỂM TRA (DEMO)
-- ======================================================

-- Demo Bài 1: Đăng ký
CALL sp_register_user('hung_gia', 'pass123', 'hung@gmail.com');
CALL sp_register_user('thanh_dat', 'pass456', 'dat@gmail.com');
-- Thử đăng ký trùng (Sẽ báo lỗi)
-- CALL sp_register_user('hung_gia', 'pass789', 'new@gmail.com'); 

-- Demo Bài 2: Đăng bài
CALL sp_create_post(1, 'Chào mừng đến với Mini Social Network!');
CALL sp_create_post(2, 'Hôm nay trời đẹp quá!');

-- Demo Bài 3: Like/Unlike
INSERT INTO Likes(user_id, post_id) VALUES (2, 1); -- User 2 thích bài User 1
SELECT post_id, content, like_count FROM Posts; -- like_count sẽ là 1

DELETE FROM Likes WHERE user_id = 2 AND post_id = 1;
SELECT post_id, content, like_count FROM Posts; -- like_count về 0

-- Demo Bài 4 & 5: Kết bạn
CALL sp_send_friend_request(1, 2);
CALL sp_accept_friend(1, 2);
SELECT * FROM Friends; -- Sẽ thấy 2 bản ghi (1-2 và 2-1) cùng status 'accepted'

-- Demo Bài 8: Xóa người dùng
CALL sp_delete_user(1);
SELECT * FROM Users;
SELECT * FROM Posts; -- Bài viết của User 1 cũng tự động biến mất

-- Kiểm tra log cuối cùng
SELECT * FROM system_log;