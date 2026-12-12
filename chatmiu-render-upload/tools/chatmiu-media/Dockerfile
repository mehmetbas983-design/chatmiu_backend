FROM node:22-bookworm-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY deployment.mjs match_server.mjs match_http.mjs match.mjs match_countries.mjs match_video.mjs match_age.mjs cloud_connectivity_check.mjs server.mjs broadcast_policy.mjs ./
ENV NODE_ENV=production CHATMIU_ENV=cloud CHATMIU_FIREBASE_PROJECT_ID=chatmiu CHATMIU_HTTP_BIND=managed CHATMIU_READINESS_ONLY=false PORT=10000
USER node
EXPOSE 10000
CMD ["node", "match_server.mjs", "--cloud-only"]
