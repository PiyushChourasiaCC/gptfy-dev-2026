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
import { WebSocket as WS, } from "ws";
export const WebSocket = WS;
export const sendMessage = (socket, message) => {
    return new Promise((resolve, reject) => {
        socket.send(message, (error) => {
            if (error) {
                reject(error);
            }
            else {
                resolve();
            }
        });
    });
};
export function getWebsocket(settings) {
    return __awaiter(this, void 0, void 0, function* () {
        if (settings.policy != undefined) {
            settings = yield settings.policy(settings);
        }
        return new WebSocket(settings.uri, settings.protocols, {
            headers: settings.headers,
        });
    });
}
