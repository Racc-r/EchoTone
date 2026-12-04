package main

import (
	"context"
	"net/http"
)

func withAuthContext(ctx context.Context, ac *authContext) context.Context {
	return context.WithValue(ctx, authKey, ac)
}

func authFrom(r *http.Request) *authContext {
	ac, _ := r.Context().Value(authKey).(*authContext)
	return ac
}
