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
var __asyncValues = (this && this.__asyncValues) || function (o) {
    if (!Symbol.asyncIterator) throw new TypeError("Symbol.asyncIterator is not defined.");
    var m = o[Symbol.asyncIterator], i;
    return m ? m.call(o) : (o = typeof __values === "function" ? __values(o) : o[Symbol.iterator](), i = {}, verb("next"), verb("throw"), verb("return"), i[Symbol.asyncIterator] = function () { return this; }, i);
    function verb(n) { i[n] = o[n] && function (v) { return new Promise(function (resolve, reject) { v = o[n](v), settle(resolve, reject, v.done, v.value); }); }; }
    function settle(resolve, reject, d, v) { Promise.resolve(v).then(function(v) { resolve({ value: v, done: d }); }, reject); }
};
var __await = (this && this.__await) || function (v) { return this instanceof __await ? (this.v = v, this) : new __await(v); }
var __asyncGenerator = (this && this.__asyncGenerator) || function (thisArg, _arguments, generator) {
    if (!Symbol.asyncIterator) throw new TypeError("Symbol.asyncIterator is not defined.");
    var g = generator.apply(thisArg, _arguments || []), i, q = [];
    return i = Object.create((typeof AsyncIterator === "function" ? AsyncIterator : Object).prototype), verb("next"), verb("throw"), verb("return", awaitReturn), i[Symbol.asyncIterator] = function () { return this; }, i;
    function awaitReturn(f) { return function (v) { return Promise.resolve(v).then(f, reject); }; }
    function verb(n, f) { if (g[n]) { i[n] = function (v) { return new Promise(function (a, b) { q.push([n, v, a, b]) > 1 || resume(n, v); }); }; if (f) i[n] = f(i[n]); } }
    function resume(n, v) { try { step(g[n](v)); } catch (e) { settle(q[0][3], e); } }
    function step(r) { r.value instanceof __await ? Promise.resolve(r.value.v).then(fulfill, reject) : settle(q[0][2], r); }
    function fulfill(value) { resume("next", value); }
    function reject(value) { resume("throw", value); }
    function settle(f, v) { if (f(v), q.shift(), q.length) resume(q[0][0], q[0][1]); }
};
import { isServerMessageType } from "./model-utils";
import { validationError, validationSuccess, WebSocketClient, } from "./util/websocket-client";
import { isCredential, isKeyCredential, } from "./util/auth";
import { isRTAzureOpenAIOptions, isRTOpenAIOptions, } from "./util/interfaces";
import { azureOpenAISettings, openAISettings, } from "./util/connection-settings";
import { MessageQueueWithError, SharedEndQueue } from "./util/message_queue";
import { generateId } from "./util/crypto";
export class LowLevelRTClient {
    getWebsocket(settings) {
        const handler = {
            validate: (event) => {
                if (typeof event.data !== "string") {
                    return validationError(new Error("Invalid message type"));
                }
                try {
                    const data = JSON.parse(event.data);
                    if (isServerMessageType(data)) {
                        return validationSuccess(data);
                    }
                    return validationError(new Error("Invalid message type"));
                }
                catch (error) {
                    return validationError(new Error("Invalid JSON message"));
                }
            },
            serialize: (message) => JSON.stringify(message),
        };
        return new WebSocketClient(settings, handler);
    }
    constructor(uriOrCredential, credentialOrOptions, options) {
        const settings = (() => {
            if (isKeyCredential(uriOrCredential) &&
                isRTOpenAIOptions(credentialOrOptions)) {
                return openAISettings(uriOrCredential, credentialOrOptions);
            }
            else if (isCredential(credentialOrOptions) &&
                isRTAzureOpenAIOptions(options)) {
                return azureOpenAISettings(uriOrCredential, credentialOrOptions, options);
            }
            else {
                throw new Error("Invalid combination of arguments to initialize the Realtime client");
            }
        })();
        this.requestId = settings.requestId;
        this.client = this.getWebsocket(settings);
    }
    messages() {
        return __asyncGenerator(this, arguments, function* messages_1() {
            var _a, e_1, _b, _c;
            try {
                for (var _d = true, _e = __asyncValues(this.client), _f; _f = yield __await(_e.next()), _a = _f.done, !_a; _d = true) {
                    _c = _f.value;
                    _d = false;
                    const message = _c;
                    yield yield __await(message);
                }
            }
            catch (e_1_1) { e_1 = { error: e_1_1 }; }
            finally {
                try {
                    if (!_d && !_a && (_b = _e.return)) yield __await(_b.call(_e));
                }
                finally { if (e_1) throw e_1.error; }
            }
        });
    }
    send(message) {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.client.send(message);
        });
    }
    close() {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.client.close();
        });
    }
}
export class RTError extends Error {
    constructor(errorDetails) {
        super(errorDetails.message);
        this.errorDetails = errorDetails;
        Object.setPrototypeOf(this, RTError.prototype);
    }
    get code() {
        return this.errorDetails.code;
    }
    get param() {
        return this.errorDetails.param;
    }
    get eventId() {
        return this.errorDetails.event_id;
    }
}
class RTInputAudioItem {
    constructor(id, audioStartMillis, hasTranscription, queue) {
        this.id = id;
        this.audioStartMillis = audioStartMillis;
        this.hasTranscription = hasTranscription;
        this.queue = queue;
        this.type = "input_audio";
        this.audioEndMillis = undefined;
        this.transcription = undefined;
        this.waitPromise = null;
    }
    static create(id, audioStartMillis, hasTranscription, queue) {
        return new RTInputAudioItem(id, audioStartMillis, hasTranscription, queue);
    }
    wait() {
        return __awaiter(this, void 0, void 0, function* () {
            const itemIdValidMessage = (message) => [
                "input_audio_buffer.speech_stopped",
                "conversation.item.input_audio_transcription.completed",
                "conversation.item.input_audio_transcription.failed",
            ].includes(message.type);
            while (true) {
                const message = yield this.queue.receive((m) => (itemIdValidMessage(m) && m.item_id == this.id) ||
                    (m.type === "conversation.item.created" && m.item.id == this.id));
                if (message === null) {
                    return;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "input_audio_buffer.speech_stopped") {
                    this.audioEndMillis = message.audio_end_ms;
                    if (!this.hasTranscription) {
                        return;
                    }
                }
                else if (message.type === "conversation.item.created" &&
                    !this.hasTranscription) {
                    return;
                }
                else if (message.type === "conversation.item.input_audio_transcription.completed") {
                    this.transcription = message.transcript;
                    return;
                }
                else if (message.type === "conversation.item.input_audio_transcription.failed") {
                    throw new RTError(message.error);
                }
            }
        });
    }
    waitForCompletion() {
        if (!this.waitPromise) {
            this.waitPromise = this.wait();
        }
        return this.waitPromise;
    }
}
/* TODO: Move to PAL so we use Buffer.from in Node */
function decodeBase64(base64) {
    const binaryString = atob(base64);
    const length = binaryString.length;
    const uint8Array = new Uint8Array(length);
    for (let i = 0; i < length; i++) {
        uint8Array[i] = binaryString.charCodeAt(i);
    }
    return uint8Array;
}
class RTAudioContent {
    constructor(message, queue) {
        this.queue = queue;
        this.type = "audio";
        this.itemId = message.item_id;
        this.contentIndex = message.content_index;
        if (message.part.type !== "audio") {
            throw new Error("Unexpected part type");
        }
        this.part = message.part;
        this.contentQueue = new SharedEndQueue(() => this.receiveContent(), (m) => m !== null && m.type === "error", (m) => m !== null && m.type === "response.content_part.done");
    }
    static create(message, queue) {
        return new RTAudioContent(message, queue);
    }
    get transcript() {
        return this.part.transcript;
    }
    receiveContent() {
        function isValidMessage(m) {
            return [
                "response.audio.delta",
                "response.audio.done",
                "response.audio_transcript.delta",
                "response.audio_transcript.done",
                "response.content_part.done",
            ].includes(m.type);
        }
        return this.queue.receive((m) => isValidMessage(m) &&
            m.item_id === this.itemId &&
            m.content_index === this.contentIndex);
    }
    audioChunks() {
        return __asyncGenerator(this, arguments, function* audioChunks_1() {
            while (true) {
                const message = yield __await(this.contentQueue.receive((m) => m !== null &&
                    ["response.audio.delta", "response.audio.done"].includes(m.type)));
                if (message === null) {
                    break;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.content_part.done") {
                    if (message.part.type !== "audio") {
                        throw new Error("Unexpected part type");
                    }
                    this.part = message.part;
                    break;
                }
                else if (message.type === "response.audio.delta") {
                    const buffer = decodeBase64(message.delta);
                    yield yield __await(buffer);
                }
                else if (message.type === "response.audio.done") {
                    // We are skipping this as it's information is already provided by 'response.content_part.done'
                    // and that is a better signal to end the iteration
                    continue;
                }
            }
        });
    }
    transcriptChunks() {
        return __asyncGenerator(this, arguments, function* transcriptChunks_1() {
            while (true) {
                const message = yield __await(this.contentQueue.receive((m) => m !== null &&
                    [
                        "response.audio_transcript.delta",
                        "response.audio_transcript.done",
                    ].includes(m.type)));
                if (message === null) {
                    break;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.content_part.done") {
                    if (message.part.type !== "audio") {
                        throw new Error("Unexpected part type");
                    }
                    this.part = message.part;
                    break;
                }
                else if (message.type === "response.audio_transcript.delta") {
                    yield yield __await(message.delta);
                }
                else if (message.type === "response.audio_transcript.done") {
                    // We are skipping this as it's information is already provided by 'response.content_part.done'
                    // and that is a better signal to end the iteration
                    continue;
                }
            }
        });
    }
}
class RTTextContent {
    constructor(message, queue) {
        this.queue = queue;
        this.type = "text";
        this.itemId = message.item_id;
        this.contentIndex = message.content_index;
        if (message.part.type !== "text") {
            throw new Error("Unexpected part type");
        }
        this.part = message.part;
    }
    static create(message, queue) {
        return new RTTextContent(message, queue);
    }
    get text() {
        return this.part.text;
    }
    textChunks() {
        return __asyncGenerator(this, arguments, function* textChunks_1() {
            while (true) {
                const message = yield __await(this.queue.receive((m) => (m.type === "response.content_part.done" ||
                    m.type === "response.text.delta" ||
                    m.type === "response.text.done") &&
                    m.item_id === this.itemId &&
                    m.content_index === this.contentIndex));
                if (message === null) {
                    break;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.content_part.done") {
                    if (message.part.type !== "text") {
                        throw new Error("Unexpected part type");
                    }
                    this.part = message.part;
                    break;
                }
                else if (message.type === "response.text.delta") {
                    yield yield __await(message.delta);
                }
                else if (message.type === "response.text.done") {
                    // We are skipping this as it's information is already provided by 'response.content_part.done'
                    // and that is a better signal to end the iteration
                    continue;
                }
            }
        });
    }
}
class RTMessageItem {
    constructor(responseId, item, previousItemId, queue) {
        this.responseId = responseId;
        this.item = item;
        this.previousItemId = previousItemId;
        this.queue = queue;
        this.type = "message";
    }
    static create(responseId, item, previousItemId, queue) {
        return new RTMessageItem(responseId, item, previousItemId, queue);
    }
    get id() {
        return this.item.id;
    }
    get role() {
        return this.item.role;
    }
    get status() {
        return this.item.status;
    }
    [Symbol.asyncIterator]() {
        return __asyncGenerator(this, arguments, function* _a() {
            while (true) {
                const message = yield __await(this.queue.receive((m) => (m.type === "response.content_part.added" && m.item_id === this.id) ||
                    (m.type === "response.output_item.done" && m.item.id === this.id)));
                if (message === null) {
                    break;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.output_item.done") {
                    if (message.item.type === "message") {
                        this.item = message.item;
                    }
                    else {
                        throw new Error("Unexpected item type");
                    }
                    break;
                }
                else if (message.type === "response.content_part.added") {
                    if (message.part.type === "audio") {
                        yield yield __await(RTAudioContent.create(message, this.queue));
                    }
                    else if (message.part.type === "text") {
                        yield yield __await(RTTextContent.create(message, this.queue));
                    }
                    else {
                        throw new Error(`Unexpected part type: ${message.part.type}`);
                    }
                }
                else {
                    throw new Error(`Unexpected message type: ${message.type}`);
                }
            }
        });
    }
}
class RTFunctionCallItem {
    constructor(responseId, item, previousItemId, queue) {
        this.responseId = responseId;
        this.item = item;
        this.previousItemId = previousItemId;
        this.queue = queue;
        this.type = "function_call";
        this.awaited = false;
        this.iterated = false;
    }
    static create(responseId, item, previousItemId, queue) {
        return new RTFunctionCallItem(responseId, item, previousItemId, queue);
    }
    get id() {
        return this.item.id;
    }
    get functionName() {
        return this.item.name;
    }
    get callId() {
        return this.item.call_id;
    }
    get arguments() {
        return this.item.arguments;
    }
    inner() {
        return __asyncGenerator(this, arguments, function* inner_1() {
            while (true) {
                const message = yield __await(this.queue.receive((m) => ((m.type == "response.function_call_arguments.delta" ||
                    m.type == "response.function_call_arguments.done") &&
                    m.item_id === this.id) ||
                    (m.type === "response.output_item.done" && m.item.id === this.id)));
                if (message === null) {
                    break;
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.output_item.done") {
                    if (message.item.type === "function_call") {
                        this.item = message.item;
                        break;
                    }
                    else {
                        throw new Error("Unexpected item type");
                    }
                }
                else if (message.type === "response.function_call_arguments.delta") {
                    yield yield __await(message.delta);
                }
                else if (message.type === "response.function_call_arguments.done") {
                    continue;
                }
                else {
                    throw new Error(`Unexpected message type: ${message.type}`);
                }
            }
        });
    }
    [Symbol.asyncIterator]() {
        return __asyncGenerator(this, arguments, function* _a() {
            if (this.awaited) {
                throw new Error("Cannot iterate after awaiting.");
            }
            this.iterated = true;
            return yield __await(this.inner());
        });
    }
    waitForCompletion() {
        return __awaiter(this, void 0, void 0, function* () {
            var _a, e_2, _b, _c;
            if (this.iterated) {
                throw new Error("Cannot await after iterating.");
            }
            this.awaited = true;
            try {
                for (var _d = true, _e = __asyncValues(this.inner()), _f; _f = yield _e.next(), _a = _f.done, !_a; _d = true) {
                    _c = _f.value;
                    _d = false;
                    const _ = _c;
                }
            }
            catch (e_2_1) { e_2 = { error: e_2_1 }; }
            finally {
                try {
                    if (!_d && !_a && (_b = _e.return)) yield _b.call(_e);
                }
                finally { if (e_2) throw e_2.error; }
            }
        });
    }
}
export function isMessageItem(item) {
    return item.type === "message";
}
export function isFunctionCallItem(item) {
    return item.type === "function_call";
}
class RTResponse {
    constructor(response, queue, client) {
        this.response = response;
        this.queue = queue;
        this.client = client;
        this.type = "response";
        this.done = false;
    }
    static create(response, queue, client) {
        return new RTResponse(response, queue, client);
    }
    get id() {
        return this.response.id;
    }
    get status() {
        return this.response.status;
    }
    get statusDetails() {
        return this.response.status_details;
    }
    get output() {
        return this.response.output;
    }
    get usage() {
        return this.response.usage;
    }
    cancel() {
        return __awaiter(this, void 0, void 0, function* () {
            var _a, e_3, _b, _c;
            yield this.client.send({
                type: "response.cancel",
            });
            try {
                for (var _d = true, _e = __asyncValues(this), _f; _f = yield _e.next(), _a = _f.done, !_a; _d = true) {
                    _c = _f.value;
                    _d = false;
                    const _ = _c;
                }
            }
            catch (e_3_1) { e_3 = { error: e_3_1 }; }
            finally {
                try {
                    if (!_d && !_a && (_b = _e.return)) yield _b.call(_e);
                }
                finally { if (e_3) throw e_3.error; }
            }
            // consume the remaining items
        });
    }
    [Symbol.asyncIterator]() {
        return {
            next: () => __awaiter(this, void 0, void 0, function* () {
                if (this.done) {
                    return { value: undefined, done: true };
                }
                const message = yield this.queue.receive((m) => (m.type === "response.done" && m.response.id === this.id) ||
                    (m.type === "response.output_item.added" &&
                        m.response_id === this.id));
                if (message === null) {
                    return { value: undefined, done: true };
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.done") {
                    this.done = true;
                    this.response = message.response;
                    return { value: undefined, done: true };
                }
                else if (message.type === "response.output_item.added") {
                    const created_message = yield this.queue.receive((m) => m.type === "conversation.item.created" &&
                        m.item.id === message.item.id);
                    if (created_message === null) {
                        return { value: undefined, done: true };
                    }
                    else if (created_message.type === "error") {
                        throw new RTError(created_message.error);
                    }
                    else if (created_message.type === "conversation.item.created") {
                        if (created_message.item.type === "message") {
                            const messageItem = RTMessageItem.create(this.id, created_message.item, created_message.previous_item_id, this.queue);
                            return { value: messageItem, done: false };
                        }
                        else if (created_message.item.type === "function_call") {
                            const functionCallItem = RTFunctionCallItem.create(this.id, created_message.item, created_message.previous_item_id, this.queue);
                            return { value: functionCallItem, done: false };
                        }
                        else {
                            throw new Error(`Unexpected item type (${created_message.item.type}.`);
                        }
                    }
                    else {
                        throw new Error(`Unexpected message type: ${created_message.type}`);
                    }
                }
                else {
                    throw new Error(`Unexpected message type: ${message.type}`);
                }
            }),
        };
    }
}
export class RTClient {
    constructor(uriOrCredential, credentialOrOptions, options) {
        this.iterating = false;
        this.client = (() => {
            if (isKeyCredential(uriOrCredential)) {
                return new LowLevelRTClient(uriOrCredential, credentialOrOptions);
            }
            else {
                return new LowLevelRTClient(uriOrCredential, credentialOrOptions, options);
            }
        })();
        this.messagesIterable = this.client.messages()[Symbol.asyncIterator]();
        this.messageQueue = new MessageQueueWithError(() => this.receiveMessages(), (m) => m.type === "error");
    }
    receiveMessages() {
        return __awaiter(this, void 0, void 0, function* () {
            const result = yield this.messagesIterable.next();
            return result.done ? null : result.value;
        });
    }
    get requestId() {
        return this.client.requestId;
    }
    init() {
        if (this.initPromise !== undefined) {
            return this.initPromise;
        }
        this.initPromise = (() => __awaiter(this, void 0, void 0, function* () {
            if (this.session !== undefined) {
                return;
            }
            const message = yield this.messageQueue.receive((m) => m.type === "session.created");
            if (message === null) {
                throw new Error("Failed to initialize session");
            }
            if (message.type === "error") {
                throw new RTError(message.error);
            }
            if (message.type !== "session.created") {
                throw new Error("Unexpected message type");
            }
            this.session = message.session;
        }))();
        return this.initPromise;
    }
    configure(params) {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            yield this.client.send({
                type: "session.update",
                session: params,
            });
            const message = yield this.messageQueue.receive((m) => m.type === "session.updated");
            if (message === null) {
                throw new Error("Failed to update session");
            }
            if (message.type === "error") {
                throw new RTError(message.error);
            }
            if (message.type !== "session.updated") {
                throw new Error("Unexpected message type");
            }
            this.session = message.session;
            return this.session;
        });
    }
    sendAudio(audio) {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            const base64 = btoa(String.fromCharCode(...audio));
            yield this.client.send({
                type: "input_audio_buffer.append",
                audio: base64,
            });
        });
    }
    commitAudio() {
        return __awaiter(this, void 0, void 0, function* () {
            var _a, _b;
            yield this.init();
            yield this.client.send({ type: "input_audio_buffer.commit" });
            const message = yield this.messageQueue.receive((m) => m.type === "input_audio_buffer.committed");
            if (message === null) {
                throw new Error("Failed to commit audio");
            }
            else if (message.type === "error") {
                throw new RTError(message.error);
            }
            else if (message.type === "input_audio_buffer.committed") {
                return RTInputAudioItem.create(message.item_id, undefined, ((_a = this.session) === null || _a === void 0 ? void 0 : _a.input_audio_transcription) !== undefined &&
                    ((_b = this.session) === null || _b === void 0 ? void 0 : _b.input_audio_transcription) !== null, this.messageQueue);
            }
            else {
                throw new Error("Unexpected message type");
            }
        });
    }
    clearAudio() {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            yield this.client.send({ type: "input_audio_buffer.clear" });
            const message = yield this.messageQueue.receive((m) => m.type === "input_audio_buffer.cleared");
            if (message === null) {
                throw new Error("Failed to clear audio");
            }
            else if (message.type === "error") {
                throw new RTError(message.error);
            }
            else if (message.type !== "input_audio_buffer.cleared") {
                throw new Error("Unexpected message type");
            }
        });
    }
    sendItem(item, previousItemId) {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            item.id = item.id || generateId("item", 32);
            yield this.client.send({
                type: "conversation.item.create",
                previous_item_id: previousItemId,
                item,
            });
            const message = yield this.messageQueue.receive((m) => m.type === "conversation.item.created" && m.item.id === item.id);
            if (message === null) {
                throw new Error("Failed to create item");
            }
            else if (message.type === "error") {
                throw new RTError(message.error);
            }
            else if (message.type === "conversation.item.created") {
                return message.item;
            }
            else {
                throw new Error("Unexpected message type");
            }
        });
    }
    removeItem(itemId) {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            yield this.client.send({
                type: "conversation.item.delete",
                item_id: itemId,
            });
            const message = yield this.messageQueue.receive((m) => m.type === "conversation.item.deleted" && m.item_id === itemId);
            if (message === null) {
                throw new Error("Failed to delete item");
            }
            else if (message.type === "error") {
                throw new RTError(message.error);
            }
            else if (message.type === "conversation.item.deleted") {
                return;
            }
            else {
                throw new Error("Unexpected message type");
            }
        });
    }
    generateResponse() {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.init();
            yield this.client.send({ type: "response.create" });
            if (!this.iterating) {
                const message = yield this.messageQueue.receive((m) => m.type === "response.created");
                if (message === null) {
                    throw new Error("Failed to create response");
                }
                else if (message.type === "error") {
                    throw new RTError(message.error);
                }
                else if (message.type === "response.created") {
                    return RTResponse.create(message.response, this.messageQueue, this.client);
                }
                throw new Error("Unexpected message type");
            }
            return undefined;
        });
    }
    events() {
        return __asyncGenerator(this, arguments, function* events_1() {
            var _a, _b;
            // TODO: Add the updated quota message as a control type of event.
            try {
                this.iterating = true;
                while (true) {
                    const message = yield __await(this.messageQueue.receive((m) => m.type === "input_audio_buffer.speech_started" ||
                        m.type === "response.created"));
                    if (message === null) {
                        break;
                    }
                    else if (message.type === "error") {
                        throw new RTError(message.error);
                    }
                    else if (message.type === "input_audio_buffer.speech_started") {
                        yield yield __await(RTInputAudioItem.create(message.item_id, message.audio_start_ms, ((_a = this.session) === null || _a === void 0 ? void 0 : _a.input_audio_transcription) !== undefined &&
                            ((_b = this.session) === null || _b === void 0 ? void 0 : _b.input_audio_transcription) !== null, this.messageQueue));
                    }
                    else if (message.type === "response.created") {
                        yield yield __await(RTResponse.create(message.response, this.messageQueue, this.client));
                    }
                    else {
                        throw new Error("Unexpected message type");
                    }
                }
            }
            finally {
                this.iterating = false;
            }
        });
    }
    close() {
        return __awaiter(this, void 0, void 0, function* () {
            yield this.client.close();
        });
    }
}
