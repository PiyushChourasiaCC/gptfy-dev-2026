// Copyright (c) Microsoft Corporation.
// Licensed under the MIT License.
export function isKeyCredential(credential) {
    return (typeof credential === "object" &&
        credential !== null &&
        "key" in credential &&
        typeof credential.key === "string");
}
export function isTokenCredential(credential) {
    return (typeof credential === "object" &&
        credential !== null &&
        "getToken" in credential &&
        typeof credential.getToken === "function");
}
export const isCredential = (credential) => isKeyCredential(credential) || isTokenCredential(credential);
