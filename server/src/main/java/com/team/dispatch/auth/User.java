package com.team.dispatch.auth;

// One row of the users table
// in the UserDao we will need to map each tuple from the database to a User record using the UserMapper
public record User(
        long id,
        Role role,
        String fullName,
        String email,
        String passwordHash,
        String phone) {
}


// Why User is not in AuthDtos?
// because it represents a row in the database table, it never travels to the client side
// the UserDao returns it so that the service can use it
// so it has a different purpose from DTOs