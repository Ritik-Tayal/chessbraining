package com.chessbraining.api.auth;

import java.util.UUID;
import jakarta.persistence.*;

@Entity
@Table(name = "player_accounts")
class Account {
    @Id
    String id = "acct_" + UUID.randomUUID();

    @Column(nullable = false, unique = true, length = 254)
    String email;

    @Column(unique = true)
    String googleSubject;

    String passwordHash;

    protected Account() {}

    Account(String email, String passwordHash, String googleSubject) {
        this.email = email;
        this.passwordHash = passwordHash;
        this.googleSubject = googleSubject;
    }
}
