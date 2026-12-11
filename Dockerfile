FROM node:22-bookworm-slim
WORKDIR /app
COPY tools/chatmiu-media/package.json tools/chatmiu-media/package-lock.json ./
RUN npm ci --omit=dev
COPY tools/chatmiu-media/deployment.mjs tools/chatmiu-media/match_server.mjs tools/chatmiu-media/match_http.mjs tools/chatmiu-media/match.mjs tools/chatmiu-media/match_countries.mjs tools/chatmiu-media/match_video.mjs tools/chatmiu-media/match_age.mjs tools/chatmiu-media/cloud_connectivity_check.mjs tools/chatmiu-media/server.mjs tools/chatmiu-media/broadcast_policy.mjs ./
ENV NODE_ENV=production CHATMIU_ENV=cloud CHATMIU_FIREBASE_PROJECT_ID=chatmiu CHATMIU_HTTP_BIND=managed CHATMIU_READINESS_ONLY=false PORT=10000
USER node
EXPOSE 10000
CMD ["node", "match_server.mjs", "--cloud-only"]
