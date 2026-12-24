-- PostgreSQL installations that manage schema changes outside Hibernate.
CREATE TABLE IF NOT EXISTS player_accounts (
    id varchar(255) PRIMARY KEY,
    email varchar(254) NOT NULL UNIQUE,
    google_subject varchar(255) UNIQUE,
    password_hash varchar(255)
);
