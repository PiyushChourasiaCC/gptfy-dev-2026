// Copyright (c) Microsoft Corporation.
// Licensed under the MIT License.
var __awaiter = (this && this.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
import { isKeyCredential } from "./auth";
function getUserAgent() {
    return `ms-rtclient/PACKAGE_VERSION`;
}
export function openAISettings(credential, options) {
    const uri = new URL("wss://api.openai.com/v1/realtime");
    uri.searchParams.set("model", options.model);
    return {
        uri,
        headers: {
            Authorization: `Bearer ${credential.key}`,
            "openai-beta": "realtime=v1",
            "User-Agent": "openai-node",
        },
    };
}
export function azureOpenAISettings(uri, credential, options) {
    var _a;
    const requestId = (_a = options.requestId) !== null && _a !== void 0 ? _a : crypto.randomUUID();
    const scopes = ["https://cognitiveservices.azure.com/.default"];
    uri.searchParams.set("api-version", "2024-10-01-preview");
    uri.searchParams.set("deployment", options.deployment);
    uri.pathname = "openai/realtime";
    return {
        uri,
        headers: {
            "User-Agent": getUserAgent(),
            "x-ms-client-request-id": requestId,
        },
        policy: (settings) => __awaiter(this, void 0, void 0, function* () {
            if (isKeyCredential(credential)) {
                settings.headers = Object.assign(Object.assign({}, settings.headers), { "api-key": credential.key });
            }
            else {
                const token = yield credential.getToken(scopes);
                settings.headers = Object.assign(Object.assign({}, settings.headers), { Authorization: `Bearer ${token.token}`, requestId });
            }
            return settings;
        }),
    };
}
