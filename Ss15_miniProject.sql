CREATE DATABASE mini_social_network;
USE mini_social_network;

CREATE TABLE users (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    username VARCHAR(50) NOT NULL UNIQUE,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE posts (
    post_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    like_count INT DEFAULT 0,
    comment_count INT DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_posts_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE comments (
    comment_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_comments_post
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_comments_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE likes (
    like_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_like UNIQUE (user_id, post_id),

    CONSTRAINT fk_likes_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_likes_post
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE friends (
    friendship_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_friend_status
        CHECK (status IN ('pending', 'accepted')),

    CONSTRAINT chk_not_self_friend
        CHECK (user_id <> friend_id),

    CONSTRAINT fk_friends_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_friends_friend
        FOREIGN KEY (friend_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE UNIQUE INDEX uq_friend_pair
ON friends (
    (LEAST(user_id, friend_id)),
    (GREATEST(user_id, friend_id))
);

CREATE TABLE post_logs (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT,
    user_id INT,
    deleted_at DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE FULLTEXT INDEX idx_post_content
ON posts(content);

CREATE VIEW vw_user_profile AS
SELECT 
    u.user_id,
    u.username,
    u.email,
    u.created_at,
    COUNT(DISTINCT p.post_id) AS total_posts,
    COALESCE(SUM(p.like_count),0) AS total_likes,
    COALESCE(SUM(p.comment_count),0) AS total_comments
FROM users u
LEFT JOIN posts p
ON u.user_id = p.user_id
GROUP BY u.user_id;

DELIMITER $$

CREATE TRIGGER tg_like_insert
AFTER INSERT ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = like_count + 1
    WHERE post_id = NEW.post_id;
END$$

CREATE TRIGGER tg_like_delete
AFTER DELETE ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = like_count - 1
    WHERE post_id = OLD.post_id;
END$$

CREATE TRIGGER tg_comment_insert
AFTER INSERT ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = comment_count + 1
    WHERE post_id = NEW.post_id;
END$$

CREATE TRIGGER tg_comment_delete
AFTER DELETE ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = comment_count - 1
    WHERE post_id = OLD.post_id;
END$$

CREATE TRIGGER tg_post_delete_log
AFTER DELETE ON posts
FOR EACH ROW
BEGIN
    INSERT INTO post_logs(post_id, user_id)
    VALUES(OLD.post_id, OLD.user_id);
END$$

CREATE PROCEDURE sp_register_user(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    INSERT INTO users(username, password, email)
    VALUES(
        p_username,
        SHA2(p_password, 256),
        p_email
    );
END$$

CREATE PROCEDURE sp_create_post(
    IN p_user_id INT,
    IN p_content TEXT
)
BEGIN
    INSERT INTO posts(user_id, content)
    VALUES(p_user_id, p_content);
END$$

CREATE PROCEDURE sp_accept_friend(
    IN p_user_id INT,
    IN p_friend_id INT
)
BEGIN
    UPDATE friends
    SET status = 'accepted'
    WHERE (
        user_id = p_user_id
        AND friend_id = p_friend_id
    )
    OR (
        user_id = p_friend_id
        AND friend_id = p_user_id
    );
END$$

CREATE PROCEDURE sp_remove_friend(
    IN p_user_id INT,
    IN p_friend_id INT
)
BEGIN
    DELETE FROM friends
    WHERE (
        user_id = p_user_id
        AND friend_id = p_friend_id
    )
    OR (
        user_id = p_friend_id
        AND friend_id = p_user_id
    );
END$$

CREATE PROCEDURE sp_user_activity_report(
    IN p_user_id INT
)
BEGIN
    SELECT
        u.user_id,
        u.username,
        COUNT(DISTINCT p.post_id) AS total_posts,
        COALESCE(SUM(p.like_count),0) AS total_likes,
        COALESCE(SUM(p.comment_count),0) AS total_comments
    FROM users u
    LEFT JOIN posts p
    ON u.user_id = p.user_id
    WHERE u.user_id = p_user_id
    GROUP BY u.user_id;
END$$

CREATE PROCEDURE sp_friend_suggestions(
    IN p_user_id INT
)
BEGIN
    WITH user_friends AS (
        SELECT 
            CASE
                WHEN user_id = p_user_id THEN friend_id
                ELSE user_id
            END AS friend_user
        FROM friends
        WHERE status = 'accepted'
        AND (user_id = p_user_id OR friend_id = p_user_id)
    ),
    mutual_friends AS (
        SELECT 
            CASE
                WHEN f.user_id = uf.friend_user THEN f.friend_id
                ELSE f.user_id
            END AS suggested_user,
            COUNT(*) AS mutual_count
        FROM friends f
        JOIN user_friends uf
        ON (
            f.user_id = uf.friend_user
            OR f.friend_id = uf.friend_user
        )
        WHERE f.status = 'accepted'
        AND (
            CASE
                WHEN f.user_id = uf.friend_user THEN f.friend_id
                ELSE f.user_id
            END
        ) <> p_user_id
        GROUP BY suggested_user
    )
    SELECT 
        u.user_id,
        u.username,
        mf.mutual_count
    FROM mutual_friends mf
    JOIN users u
    ON mf.suggested_user = u.user_id
    ORDER BY mf.mutual_count DESC;
END$$

CREATE PROCEDURE sp_delete_post(
    IN p_post_id INT,
    IN p_user_id INT
)
BEGIN
    START TRANSACTION;

    DELETE FROM posts
    WHERE post_id = p_post_id
    AND user_id = p_user_id;

    COMMIT;
END$$

CREATE PROCEDURE sp_delete_user(
    IN p_user_id INT
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
    END;

    START TRANSACTION;

    DELETE FROM likes
    WHERE user_id = p_user_id;

    DELETE FROM comments
    WHERE user_id = p_user_id;

    DELETE FROM friends
    WHERE user_id = p_user_id
       OR friend_id = p_user_id;

    DELETE FROM posts
    WHERE user_id = p_user_id;

    DELETE FROM users
    WHERE user_id = p_user_id;

    COMMIT;
END$$

DELIMITER ;

INSERT INTO users(username, password, email)
VALUES
('alice', SHA2('123456',256), 'alice@gmail.com'),
('bob', SHA2('123456',256), 'bob@gmail.com'),
('charlie', SHA2('123456',256), 'charlie@gmail.com');

CALL sp_create_post(1, 'Hello world');
CALL sp_create_post(2, 'My first post');

INSERT INTO likes(user_id, post_id)
VALUES(2,1);

INSERT INTO comments(post_id, user_id, content)
VALUES(1,3,'Nice post');

INSERT INTO friends(user_id, friend_id, status)
VALUES(1,2,'pending');

CALL sp_accept_friend(1,2);

SELECT * FROM vw_user_profile;

CALL sp_user_activity_report(1);

CALL sp_friend_suggestions(1);

SELECT * FROM posts;

SELECT * FROM post_logs;