CREATE DATABASE IF NOT EXISTS ledgerlens_test CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE DATABASE IF NOT EXISTS ledgerlens_browser CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
GRANT ALL PRIVILEGES ON ledgerlens_test.* TO 'ledgerlens'@'%';
GRANT ALL PRIVILEGES ON ledgerlens_browser.* TO 'ledgerlens'@'%';
