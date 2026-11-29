import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { hvigor } from '@ohos/hvigor';
import { appTasks, OhosAppContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';

const LOCAL_SIGNING_CONFIG_PATH = path.join(
  os.homedir(),
  '.ohos',
  'moontide-signing',
  'hvigor-signing-configs.json'
);

type SigningConfigs = NonNullable<ReturnType<OhosAppContext['getBuildProfileOpt']>['app']['signingConfigs']>;

interface LocalSigningConfigWrapper {
  signingConfigs?: SigningConfigs;
  app?: {
    signingConfigs?: SigningConfigs;
  };
}

function loadLocalSigningConfigs(): SigningConfigs | undefined {
  if (!fs.existsSync(LOCAL_SIGNING_CONFIG_PATH)) {
    return undefined;
  }
  const parsed = JSON.parse(fs.readFileSync(LOCAL_SIGNING_CONFIG_PATH, 'utf8')) as
    | SigningConfigs
    | LocalSigningConfigWrapper;
  if (Array.isArray(parsed)) {
    return parsed.length > 0 ? parsed : undefined;
  }
  const nested = parsed.signingConfigs ?? parsed.app?.signingConfigs;
  return Array.isArray(nested) && nested.length > 0 ? nested : undefined;
}

hvigor.nodesEvaluated(() => {
  const rootNode = hvigor.getRootNode();
  const appContext = rootNode.getContext(OhosPluginId.OHOS_APP_PLUGIN) as OhosAppContext | undefined;
  if (!appContext) {
    return;
  }
  const buildProfile = appContext.getBuildProfileOpt();
  if (buildProfile.app?.signingConfigs && buildProfile.app.signingConfigs.length > 0) {
    return;
  }
  const localConfigs = loadLocalSigningConfigs();
  if (localConfigs) {
    buildProfile.app.signingConfigs = localConfigs;
    appContext.setBuildProfileOpt(buildProfile);
  }
});

export default {
  system: appTasks,
  plugins: []
};
