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
const _WS = WebSocket;
const _CloseEvent = CloseEvent;
const _ErrorEvent = ErrorEvent;
const _MessageEvent = MessageEvent;
export { _WS as WebSocket, _MessageEvent as MessageEvent, _CloseEvent as CloseEvent, _ErrorEvent as ErrorEvent, };
export const sendMessage = (socket, message) => {
    if (socket.readyState !== WebSocket.OPEN) {
        return Promise.reject(new Error("Socket is not open"));
    }
    socket.send(message);
    return Promise.resolve();
};
export function getWebsocket(settings) {
    return __awaiter(this, void 0, void 0, function* () {
        if (settings.policy != undefined) {
            settings = yield settings.policy(settings);
        }
        if (settings.headers != undefined) {
            throw new Error("Headers are not supported in the browser");
        }
        return new WebSocket(settings.uri, settings.protocols);
    });
}
