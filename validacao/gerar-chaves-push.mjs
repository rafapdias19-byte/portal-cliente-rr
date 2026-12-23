// Execute apenas no computador administrativo: node validacao/gerar-chaves-push.mjs email-de-contato
import {generateKeyPairSync,randomBytes} from 'node:crypto';
import {writeFileSync} from 'node:fs';
const email=process.argv[2];
if(!email||!/^\S+@\S+\.\S+$/.test(email)||/[\r\n]/.test(email))throw Error('Informe um email de contato do escritório.');
const {privateKey}=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
const jwk=privateKey.export({format:'jwk'});
const pub=Buffer.concat([Buffer.from([4]),Buffer.from(jwk.x,'base64url'),Buffer.from(jwk.y,'base64url')]).toString('base64url');
const secret=randomBytes(32).toString('hex');
writeFileSync('rr-push-secrets.env','RR_PUSH_VAPID_JWK='+JSON.stringify(jwk)+'\nRR_PUSH_VAPID_SUBJECT=mailto:'+email+'\nRR_PUSH_JOB_SECRET='+secret+'\n',{mode:0o600,flag:'wx'});
console.log('Arquivo privado criado. Importe somente em Edge Functions > Secrets. Nunca envie ao GitHub ou ao chat.');
console.log('Chave pública para o portal: '+pub);
