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
export class MessageQueue {
    constructor(receiveDelegate) {
        this.receiveDelegate = receiveDelegate;
        this.messages = [];
        this.waitingReceivers = [];
        this.isPolling = false;
        this.pollPromise = null;
    }
    pushBack(message) {
        this.messages.push(message);
    }
    findAndRemove(predicate) {
        const index = this.messages.findIndex(predicate);
        if (index === -1) {
            return null;
        }
        return this.messages.splice(index, 1)[0];
    }
    pollReceive() {
        return __awaiter(this, void 0, void 0, function* () {
            if (this.isPolling) {
                return;
            }
            this.isPolling = true;
            this.pollPromise = this.doPollReceive();
            return this.pollPromise;
        });
    }
    doPollReceive() {
        return __awaiter(this, void 0, void 0, function* () {
            try {
                while (this.isPolling) {
                    const message = yield this.receiveDelegate();
                    if (message === null) {
                        this.notifyEndOfStream();
                        break;
                    }
                    this.notifyReceiver(message);
                    if (this.waitingReceivers.length === 0) {
                        break;
                    }
                }
            }
            catch (error) {
                this.notifyError(error);
            }
            finally {
                this.isPolling = false;
                this.pollPromise = null;
            }
        });
    }
    notifyError(error) {
        while (this.waitingReceivers.length > 0) {
            const [_predicate, [_resolve, reject], _controller] = this.waitingReceivers.shift();
            reject(error);
        }
    }
    notifyEndOfStream() {
        while (this.waitingReceivers.length > 0) {
            const [_predicate, [resolve, _reject], _controller] = this.waitingReceivers.shift();
            resolve(null);
        }
    }
    notifyReceiver(message) {
        const index = this.waitingReceivers.findIndex(([predicate, [_resolve, _reject], _controller]) => predicate(message));
        if (index === -1) {
            this.pushBack(message);
            return;
        }
        const [_predicate, [resolve, _reject], _controller] = this.waitingReceivers.splice(index, 1)[0];
        resolve(message);
    }
    queuedMessageCount() {
        return this.messages.length;
    }
    receive(predicate, abort) {
        const foundMessage = this.findAndRemove(predicate);
        if (foundMessage !== null) {
            return Promise.resolve(foundMessage);
        }
        return new Promise((resolve, reject) => __awaiter(this, void 0, void 0, function* () {
            this.waitingReceivers.push([
                predicate,
                [resolve, reject],
                abort || new AbortController(),
            ]);
            yield this.pollReceive();
        }));
    }
}
export class MessageQueueWithError extends MessageQueue {
    constructor(receiveDelegate, errorPredicate) {
        super(receiveDelegate);
        this.errorPredicate = errorPredicate;
        this.error = undefined;
    }
    notifyErrorMessage(message) {
        while (this.waitingReceivers.length > 0) {
            const [_, [resolve, _reject]] = this.waitingReceivers.shift();
            resolve(message);
        }
    }
    notifyReceiver(message) {
        if (this.errorPredicate(message)) {
            this.error = message;
            this.notifyErrorMessage(message);
            return;
        }
        const index = this.waitingReceivers.findIndex(([predicate, [_resolve, _reject], _controller]) => predicate(message));
        if (index === -1) {
            this.pushBack(message);
            return;
        }
        const [_predicate, [resolve, _reject], _controller] = this.waitingReceivers.splice(index, 1)[0];
        resolve(message);
    }
    receive(predicate) {
        const _super = Object.create(null, {
            receive: { get: () => super.receive }
        });
        return __awaiter(this, void 0, void 0, function* () {
            if (this.error !== undefined) {
                return this.error;
            }
            const message = yield _super.receive.call(this, (message) => predicate(message) || this.errorPredicate(message));
            return message;
        });
    }
}
export class SharedEndQueue {
    constructor(receiveDelegate, errorPredicate, endPredicate) {
        this.receiveDelegate = receiveDelegate;
        this.errorPredicate = errorPredicate;
        this.endPredicate = endPredicate;
        this.queue = [];
        this.lock = Promise.resolve();
    }
    receive(predicate) {
        return __awaiter(this, void 0, void 0, function* () {
            const release = yield this.acquireLock();
            try {
                for (let i = 0; i < this.queue.length; i++) {
                    const message = this.queue[i];
                    if (predicate(message)) {
                        this.queue.splice(i, 1);
                        return message;
                    }
                    else if (this.endPredicate(message)) {
                        return message;
                    }
                }
                while (true) {
                    const message = yield this.receiveDelegate();
                    if (message === null ||
                        this.errorPredicate(message) ||
                        predicate(message)) {
                        return message;
                    }
                    if (this.endPredicate(message)) {
                        this.queue.push(message);
                        return message;
                    }
                    this.queue.push(message);
                }
            }
            finally {
                release();
            }
        });
    }
    acquireLock() {
        return __awaiter(this, void 0, void 0, function* () {
            let release;
            const newLock = new Promise((resolve) => {
                release = resolve;
            });
            const oldLock = this.lock;
            this.lock = newLock;
            yield oldLock;
            return release;
        });
    }
}
