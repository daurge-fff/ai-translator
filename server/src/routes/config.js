import express from 'express';

const router = express.Router();

export let currentRemoteConfig = {
  version: '1.0.0',
  defaultTemperature: 0.3,
  maxTokens: 2048,
  presetContexts: [
    { id: '1', title: 'To an American in Slack', context: 'Casual format, US, friendly business tone' },
    { id: '2', title: 'UK English homework', context: 'British English, academic style' },
    { id: '3', title: 'Formal business email', context: 'Strict business tone, formal address' },
    { id: '4', title: 'Everyday slang', context: 'Informal, colloquial, youth slang' }
  ],
  systemPromptOverride: null,
  reduceTransparencySupported: true
};

router.get('/', (req, res) => {
  res.json(currentRemoteConfig);
});

export default router;
