import hudson.model.Node
import hudson.slaves.DumbSlave
import hudson.slaves.JNLPLauncher
import jenkins.model.Jenkins

// 컨트롤러에서 저장소 코드를 실행하지 않는다.
def controller = Jenkins.get()
controller.setNumExecutors(0)
['infra', 'deploy'].each { label ->
    def agent = controller.getNode(label)
    if (agent == null) {
        agent = new DumbSlave(label, '/var/lib/jenkins-agent', new JNLPLauncher())
        agent.setMode(Node.Mode.EXCLUSIVE)
        agent.setNumExecutors(1)
        agent.setLabelString(label)
        controller.addNode(agent)
    }
    def secret = new File(controller.rootDir, "secrets/${label}-agent")
    secret.text = agent.toComputer().getJnlpMac()
    secret.setReadable(false, false)
    secret.setReadable(true, true)
}
controller.save()
