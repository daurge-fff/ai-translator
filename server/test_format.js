// Verifies that the provider accepts response_format: json_object, which the
// translation flow depends on. The key comes from the environment.
//
//   DEPLOY_API_KEY=... node test_format.js
//
import axios from 'axios';
import dotenv from 'dotenv';

dotenv.config();

const API_BASE = (process.env.DEPLOY_API_BASE || 'https://api-cdn.deploy.com/api/v1').replace(/\/+$/, '');
const MODEL = process.env.DEPLOY_MODEL || 'deepseek-ai/deepseek-v4.1-flash-1017';

async function testWithResponseFormat() {
  const apiKey = process.env.DEPLOY_API_KEY;
  if (!apiKey) {
    console.error('DEPLOY_API_KEY is not set. Export it before running this script.');
    process.exit(1);
  }

  try {
    const response = await axios.post(`${API_BASE}/chat/completions`, {
      model: MODEL,
      response_format: { type: 'json_object' },
      max_completion_tokens: 512,
      reasoning_effort: process.env.DEPLOY_REASONING_EFFORT || 'none',
      messages: [
        { role: 'system', content: 'Respond in JSON format: {"hello": "world"}' },
        { role: 'user', content: 'Hi' },
      ],
    }, {
      headers: {
        Authorization: `Bearer ${apiKey.trim()}`,
        'Content-Type': 'application/json',
      },
      timeout: 60000,
    });
    console.log('RESPONSE WITH FORMAT:', response.data);
  } catch (err) {
    console.error('ERROR WITH FORMAT:', err.response?.status, err.response?.data || err.message);
  }
}

testWithResponseFormat();
