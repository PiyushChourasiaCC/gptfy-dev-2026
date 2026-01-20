// Copyright (c) Microsoft Corporation.
// Licensed under the MIT License.
export const isRTOpenAIOptions = (options) => {
    return (typeof options === "object" &&
        options !== null &&
        "model" in options &&
        typeof options.model === "string");
};
export const isRTAzureOpenAIOptions = (options) => {
    return (typeof options === "object" &&
        options !== null &&
        "deployment" in options &&
        typeof options.deployment === "string");
};
